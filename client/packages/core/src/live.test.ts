import { describe, expect, spyOn, test } from "bun:test";
import type { Channel } from "@pelway/contracts";
import { DEMO_CHANNEL_ID, DEMO_WORKSPACE_ID, createFakePelwayServer } from "../../../test/fake-pelway-server";
import { LiveError, LiveSession, MESSAGE_PAGE_LIMIT, type LiveSessionOptions, type PendingPost } from "./live";

const STATUS = "/v1/server/status";
const CHANNELS = `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`;
const APPROVALS = `/v1/channels/${DEMO_CHANNEL_ID}/approvals`;
const BOTS = `/v1/channels/${DEMO_CHANNEL_ID}/bot-status`;
const INBOX = `/v1/workspaces/${DEMO_WORKSPACE_ID}/inbox`;
const DECISIONS = `/v1/workspaces/${DEMO_WORKSPACE_ID}/decisions`;
const EMPTY_INBOX = { needs_my_decision: [], my_requests: [] };
const MESSAGES = `/v1/channels/${DEMO_CHANNEL_ID}/messages`;

function setup(options: Partial<LiveSessionOptions> = {}) {
  const server = createFakePelwayServer();
  const session = new LiveSession({
    serverUrl: "http://127.0.0.1:8787",
    workspaceId: DEMO_WORKSPACE_ID,
    actorId: "m-tanaka",
    fetch: server.fetch,
    ...options,
  });
  const bodies = () => session.getSnapshot().messages.map((m) => m.body);
  const draft = (body: string): PendingPost => {
    const pending = session.createPost(body);
    if (pending === null) throw new Error("チャンネルを取得していない");
    return pending;
  };
  return { server, session, bodies, draft };
}

const json = (value: unknown) => new Response(JSON.stringify(value), { status: 200 });
const failure = (promise: Promise<unknown>) =>
  promise.then(
    () => null,
    (error: unknown) => (error instanceof LiveError ? [error.kind, error.status] : error),
  );

test("スレッドへの返信は、最初の発言の id を付けて送る", async () => {
  const { server, session } = setup();
  await session.refresh();
  const root = server.messages[0]?.message_id ?? "";
  const reply = session.createPost("返信", root);
  if (reply === null) throw new Error("チャンネルを取得していない");
  await session.post(reply);
  expect(server.messages.at(-1)).toMatchObject({ body: "返信", thread_root: root });
  expect(session.getSnapshot().messages.at(-1)).toMatchObject({ body: "返信", thread_root: root });
});

// 会話の本文を、端末のディスクのキャッシュに残さない。
test("どの要求も、応答をキャッシュに残さない指定で送る", async () => {
  const sent: { method: string; cache: string | undefined }[] = [];
  const server = createFakePelwayServer();
  const { session, draft } = setup({
    actorId: "m-yamamoto",
    fetch: (url, init) => {
      sent.push({ method: init?.method ?? "GET", cache: init?.cache });
      return server.fetch(url, init);
    },
  });
  // 承認などの操作は、取得と投稿とは別の道筋で送る。
  server.addCard("card-msg-1", "納期を2週間延ばしたいです。");
  await session.refresh();
  await session.post(draft("投稿"));
  await session.approve("card-msg-1");
  expect(server.requests.map(({ path }) => path)).toContain("/v1/approvals/card-msg-1/approve");
  expect(sent.map(({ method }) => method)).toContain("GET");
  expect(sent.map(({ method }) => method)).toContain("POST");
  expect(sent.filter(({ cache }) => cache !== "no-store")).toEqual([]);
});

describe("取得", () => {
  test("チャンネル一覧と最初のチャンネルのメッセージを actor クエリ付きで取り、接続中になる", async () => {
    const { server, session } = setup();
    expect(session.getSnapshot()).toEqual({
      connection: "connecting",
      channel: null,
      messages: [],
      approvals: [],
      handovers: [],
      decisions: [],
      inbox: null,
      actorId: "m-tanaka",
      canPost: false,
      llmMode: null,
      botStatuses: [],
    });
    await session.refresh();
    expect(server.requests.map((r) => [r.method, r.path, r.query.get("actor")])).toEqual([
      ["GET", STATUS, null],
      ["GET", CHANNELS, "m-tanaka"],
      ["GET", INBOX, "m-tanaka"],
      ["GET", APPROVALS, "m-tanaka"],
      ["GET", DECISIONS, "m-tanaka"],
      ["GET", MESSAGES, "m-tanaka"],
      ["GET", BOTS, "m-tanaka"],
    ]);
    expect(session.getSnapshot()).toEqual({
      connection: "connected",
      channel: server.channel,
      messages: server.messages,
      approvals: [],
      handovers: [],
      decisions: [],
      inbox: EMPTY_INBOX,
      actorId: "m-tanaka",
      canPost: true,
      llmMode: "live",
      botStatuses: [{ member_id: "m-hal", working: 0, waiting: 0 }],
    });
  });

  test("取り直すと、ほかのユーザーの投稿が反映され、購読者に知らせる", async () => {
    const { server, session, bodies } = setup();
    await session.refresh();
    let notified = 0;
    const unsubscribe = session.subscribe(() => notified++);
    server.addMessage("m-sato", "human", "佐藤の新しい投稿");
    await session.refresh();
    expect(bodies().at(-1)).toBe("佐藤の新しい投稿");
    expect(notified).toBeGreaterThan(0);
    unsubscribe();
    const before = notified;
    await session.refresh();
    expect(notified).toBe(before);
  });

  test("最初の取得では、メッセージを待つ間も取れなかった後も、取れたチャンネルを持つ", async () => {
    const { server, session } = setup({ actorId: "m-hal" });
    let whileLoading = session.getSnapshot();
    server.responder = (request, serve) => {
      if (request.path !== MESSAGES) return serve(request);
      whileLoading = session.getSnapshot();
      return new Response(null, { status: 500 });
    };
    expect(await failure(session.refresh())).toEqual(["status", 500]);
    const empty = { messages: [], approvals: [], handovers: [], decisions: [], inbox: null, botStatuses: [] };
    const loaded = { ...empty, channel: server.channel, actorId: "m-tanaka", canPost: false, llmMode: "live" as const };
    expect(whileLoading).toEqual({ connection: "connecting", ...loaded });
    expect(session.getSnapshot()).toEqual({ connection: "offline", ...loaded });
    // 履歴を取れないまま投稿できると、投稿の成功で「接続中」になり、履歴の失敗が隠れる。
    expect(session.createPost("履歴を取る前")).toBeNull();
    server.responder = null;
    server.requests.length = 0;
    await session.refresh();
    expect(session.createPost("履歴を取った後")).not.toBeNull();
    expect(server.requests.map((r) => r.path)).toEqual([STATUS, CHANNELS, INBOX, APPROVALS, DECISIONS, MESSAGES, BOTS]);
  });

  test("最初の表示ユーザーが AI Bot のとき、替わりの人として 1 回だけ取る", async () => {
    const { server, session } = setup({ actorId: "m-hal" });
    await session.refresh();
    expect(session.getSnapshot().actorId).toBe("m-tanaka");
    expect(server.requests.map((r) => r.path)).toEqual([STATUS, CHANNELS, INBOX, APPROVALS, DECISIONS, MESSAGES, BOTS]);
  });

  test("参加しているチャンネルが無ければ、参加していない公開チャンネルを開かず、チャンネルなしにする", async () => {
    const { server, session } = setup({ actorId: "m-unknown" });
    const summary = { workspace_id: DEMO_WORKSPACE_ID, channel_id: "ch-open", name: "全社", description: "" };
    const open = { membership: "not_joined", ...summary, member_count: 3 };
    server.responder = (request, serve) => (request.path === CHANNELS ? json([open]) : serve(request));
    await session.refresh();
    expect(session.getSnapshot()).toMatchObject({ connection: "connected", channel: null, messages: [] });
    expect(server.requests.map((r) => r.path)).toEqual([STATUS, CHANNELS]);
  });

  test("1 ページに収まらない履歴は、after_seq で続きを取る", async () => {
    const { server, session } = setup();
    while (server.messages.length < MESSAGE_PAGE_LIMIT + 5) server.addMessage("m-sato", "human", "履歴");
    await session.refresh();
    expect(session.getSnapshot().messages).toEqual(server.messages);
    const pages = server.requests.filter((r) => r.path === MESSAGES).map((r) => r.query.get("after_seq"));
    expect(pages).toEqual([null, String(MESSAGE_PAGE_LIMIT)]);
  });

  test("after_seq を無視して同じページを返す応答では、終わらずに回り続けず失敗にする", async () => {
    const { server, session } = setup();
    while (server.messages.length < MESSAGE_PAGE_LIMIT) server.addMessage("m-sato", "human", "履歴");
    server.responder = (request, serve) => (request.path === MESSAGES ? json(server.messages) : serve(request));
    expect(await failure(session.refresh())).toEqual(["response", null]);
    expect(server.requests.filter((r) => r.path === MESSAGES)).toHaveLength(2);
  });

  test("サーバーが作り直されて履歴が入れ替わったら、古い一覧を残さない", async () => {
    const { server, session, bodies } = setup();
    await session.refresh();
    server.messages.length = 0;
    await session.refresh();
    expect(bodies()).toEqual([]);
  });

  test("チャンネルが 1 つも無ければ、接続中のまま空にし、投稿は作れない", async () => {
    const { server, session } = setup();
    await session.refresh();
    server.responder = (request, serve) => (request.path === CHANNELS ? json([]) : serve(request));
    await session.refresh();
    expect(session.getSnapshot()).toMatchObject({ connection: "connected", channel: null, messages: [] });
    expect(session.createPost("宛先なし")).toBeNull();
    // つながらなくなった後にチャンネルだけが取れても、履歴を取るまでは投稿できない。
    server.responder = () => new Response(null, { status: 500 });
    await failure(session.refresh());
    server.responder = (request, serve) =>
      [STATUS, CHANNELS].includes(request.path) ? serve(request) : new Response(null, { status: 500 });
    await failure(session.refresh());
    expect(session.getSnapshot()).toMatchObject({ connection: "offline", channel: server.channel, canPost: false });
    expect(session.createPost("履歴を取る前")).toBeNull();
  });
});

describe("投稿", () => {
  test("投稿は合成ヘッダーで届き、一覧の末尾に反映される", async () => {
    const { server, session, bodies, draft } = setup();
    await session.refresh();
    const saved = await session.post(draft("田中の投稿"));
    const request = server.requests.at(-1);
    expect([request?.method, request?.path, request?.search]).toEqual(["POST", MESSAGES, ""]);
    expect(request?.headers.get("x-pelway-member-id")).toBe("m-tanaka");
    expect(request?.headers.get("x-pelway-member-kind")).toBe("human");
    expect(server.messages.at(-1)).toEqual(saved);
    expect(bodies().at(-1)).toBe("田中の投稿");
  });

  test("応答を受け取れなかった投稿を、表示ユーザーを替えたあとに送り直しても、元の名義のまま 1 件になる", async () => {
    const { server, session, bodies, draft } = setup();
    await session.refresh();
    const pending = draft("届いたが応答が無い");
    server.responder = async (request, serve) => {
      await serve(request);
      throw new Error("connection reset");
    };
    expect(await failure(session.post(pending))).toEqual(["network", null]);
    expect(session.getSnapshot().connection).toBe("offline");
    server.responder = null;
    session.switchActor("m-yamamoto");
    await session.post(pending);
    expect(session.getSnapshot().connection).toBe("connected");
    await session.post(pending);
    const saved = server.messages.filter((m) => m.body === "届いたが応答が無い");
    expect(saved.map((m) => m.author_id)).toEqual(["m-tanaka"]);
    expect(bodies().filter((body) => body === "届いたが応答が無い")).toHaveLength(1);
  });

  test("サーバーが断った投稿（4xx）は失敗を返すが、切断とは扱わない", async () => {
    const { session, draft } = setup();
    await session.refresh();
    const pending = draft("最初の内容");
    await session.post(pending);
    expect(await failure(session.post({ ...pending, body: "違う内容" }))).toEqual(["status", 409]);
    expect(session.getSnapshot().connection).toBe("connected");
  });

  test("投稿の前に始めた取り直しの結果で、投稿が一覧から消えない", async () => {
    const { server, session, bodies, draft } = setup();
    await session.refresh();
    // GET の応答を保留し、POST が保留した取り直しの完了を待つことを確かめる。
    // 要求を受けた時点の一覧を写し取ってから、releaseMessages が解放されるまで応答を保留する。
    const listed = Promise.withResolvers<void>();
    const releaseMessages = Promise.withResolvers<void>();
    server.responder = async (request, serve) => {
      const response = await serve(request);
      if (request.method === "GET" && request.path === MESSAGES) {
        listed.resolve();
        await releaseMessages.promise;
      }
      return response;
    };
    const posts = () => server.requests.filter((r) => r.method === "POST" && r.path === MESSAGES);
    const refreshing = session.refresh();
    await listed.promise;
    const posting = session.post(draft("割り込んだ投稿"));
    // 要求を送る前の非同期処理が落ち着くまで待つ。取り直しの応答はまだ保留中。
    await Bun.sleep(0);
    expect(posts()).toHaveLength(0);
    releaseMessages.resolve();
    await Promise.all([refreshing, posting]);
    expect(posts()).toHaveLength(1);
    expect(bodies().at(-1)).toBe("割り込んだ投稿");
  });
});

describe("表示ユーザー", () => {
  test("切り替えた後の GET は新しい actor、POST は新しい合成ヘッダーで送る。bot や未知のメンバーには替わらない", async () => {
    const { server, session, draft } = setup();
    expect(session.switchActor("m-yamamoto")).toBe(false);
    await session.refresh();
    for (const memberId of ["m-yamamoto", "m-sato", "m-tanaka"]) {
      expect(session.switchActor(memberId)).toBe(true);
      server.requests.length = 0;
      await session.refresh();
      await session.post(draft(`${memberId} の投稿`));
      expect(server.requests.map((r) => r.query.get("actor") ?? r.headers.get("x-pelway-member-id"))).toEqual([
        // サーバーの状態は、誰が見ても同じ。
        null,
        memberId,
        memberId,
        memberId,
        memberId,
        memberId,
        memberId,
        memberId,
      ]);
    }
    expect(session.switchActor("m-hal")).toBe(false);
    expect(session.switchActor("m-unknown")).toBe(false);
    expect(session.getSnapshot().actorId).toBe("m-tanaka");
  });

  test("取得の途中で切り替わったら、新しいユーザーで取り直し、切り替えを巻き戻さない", async () => {
    const { server, session } = setup();
    await session.refresh();
    server.requests.length = 0;
    server.responder = (request, serve) => {
      session.switchActor("m-sato");
      return serve(request);
    };
    await session.refresh();
    expect(server.requests.map((r) => r.query.get("actor")).slice(-2)).toEqual(["m-sato", "m-sato"]);
    expect(session.getSnapshot()).toMatchObject({ actorId: "m-sato", connection: "connected" });
  });

  test("最初の表示ユーザーが AI Bot なら、チャンネルの先頭の人として取る", async () => {
    const { server, session } = setup({ actorId: "別の Bot" });
    server.channel.members.push({ member_id: "別の Bot", display_name: "別の Bot", member_kind: "bot" });
    await session.refresh();
    expect(server.requests.map((r) => r.query.get("actor"))).toEqual([
      null,
      "別の Bot",
      "m-tanaka",
      "m-tanaka",
      "m-tanaka",
      "m-tanaka",
      "m-tanaka",
    ]);
    expect(session.getSnapshot().actorId).toBe("m-tanaka");
  });
});

test("fetch を this なしで呼ぶ（ブラウザの fetch はメソッドとして呼ぶと失敗する）", async () => {
  const receivers: unknown[] = [];
  const { session } = setup({
    fetch: function (this: unknown, url) {
      receivers.push(this);
      return Promise.resolve(json(String(url).endsWith(STATUS) ? { status: "ready", llm: null } : []));
    },
  });
  await session.refresh();
  expect(receivers).toEqual([undefined, undefined]);
});

describe("台本モード", () => {
  test("サーバーが起動し直してモードが変わると、次の取り直しで追いつき、切断中は最後の値を残す", async () => {
    const { server, session } = setup();
    server.llmMode = "script";
    await session.refresh();
    expect(session.getSnapshot().llmMode).toBe("script");
    server.responder = () => new Response(null, { status: 503 });
    await failure(session.refresh());
    expect(session.getSnapshot()).toMatchObject({ connection: "offline", llmMode: "script" });
    server.responder = null;
    server.llmMode = "live";
    await session.refresh();
    expect(session.getSnapshot().llmMode).toBe("live");
  });

  test.each([{}, { status: "ready" }, { status: "ready", llm: "other" }, { status: "other", llm: "script" }])(
    "モードが読めない応答 %j は受け入れない",
    async (broken) => {
      const { server, session } = setup();
      server.responder = (request, serve) => (request.path === STATUS ? json(broken) : serve(request));
      expect(await failure(session.refresh())).toEqual(["response", null]);
      expect(session.getSnapshot()).toMatchObject({ connection: "offline", llmMode: null });
    },
  );

  test("安全モードのサーバーにはつながらず、台本モードとも見せない", async () => {
    const { server, session } = setup();
    server.responder = (request) =>
      request.path === STATUS
        ? json({ status: "safe_mode", reason: "db_too_new" })
        : new Response('{"code":"safe_mode"}', { status: 503 });
    expect(await failure(session.refresh())).toEqual(["status", 503]);
    expect(session.getSnapshot()).toMatchObject({ connection: "offline", llmMode: null });
  });
});

describe("切断と復帰", () => {
  const channel: Channel = createFakePelwayServer().channel;
  const { members: _members, ...channelWithoutMembers } = channel;
  test.each([
    ["接続できない", () => Promise.reject(new Error("refused")), ["network", null]],
    ["5xx", () => new Response("{}", { status: 503 }), ["status", 503]],
    ["壊れた JSON", () => new Response("{", { status: 200 }), ["response", null]],
    ["配列でない", () => json({}), ["response", null]],
    ["フィールドの欠けたチャンネル", () => json([channelWithoutMembers]), ["response", null]],
  ])("%s ときは切断にして一覧を残し、復帰すると通常に戻る", async (_name, responder, expected) => {
    const { server, session, bodies } = setup();
    await session.refresh();
    const before = bodies();
    server.responder = (request, serve) => (request.path === STATUS ? serve(request) : responder());
    expect(await failure(session.refresh())).toEqual(expected);
    expect(session.getSnapshot().connection).toBe("offline");
    expect(bodies()).toEqual(before);
    server.responder = null;
    server.addMessage("m-sato", "human", "停止中の投稿");
    await session.refresh();
    expect(session.getSnapshot().connection).toBe("connected");
    expect(bodies()).toEqual([...before, "停止中の投稿"]);
  });

  test.each([{ body: 1 }, { seq: "1" }, { member_kind: "robot" }, { thread_root: undefined }])(
    "契約の形でないメッセージ %j は受け入れない",
    async (broken) => {
      const { server, session } = setup();
      server.responder = (request, serve) =>
        request.path === MESSAGES ? json([{ ...server.messages[0], ...broken }]) : serve(request);
      expect(await failure(session.refresh())).toEqual(["response", null]);
      expect(session.getSnapshot().messages).toEqual([]);
    },
  );

  test("応答しないサーバーは、期限で切断にする", async () => {
    const { session } = setup({
      requestTimeoutMs: 5,
      fetch: (_url, init) =>
        new Promise((_resolve, reject) => init?.signal?.addEventListener("abort", () => reject(init.signal?.reason))),
    });
    expect(await failure(session.refresh())).toEqual(["timeout", null]);
    expect(session.getSnapshot().connection).toBe("offline");
  });

  test("投稿の応答が期限までに来なければ、時間切れとして切断にする", async () => {
    const { server, session, draft } = setup({ requestTimeoutMs: 20 });
    await session.refresh();
    // 偽のサーバーは signal を見ないので、期限が切れた後に fetch の失敗を返す。
    server.responder = () => Bun.sleep(60).then(() => Promise.reject(new Error("aborted")));
    expect(await failure(session.post(draft("届かない投稿")))).toEqual(["timeout", null]);
    expect(session.getSnapshot().connection).toBe("offline");
  });
});

test("本文・client_msg_id・応答の中身を console にもエラーにも出さない", async () => {
  const methods = ["log", "info", "warn", "error", "debug"] as const;
  const spies = methods.map((method) => spyOn(console, method).mockImplementation(() => undefined));
  try {
    const { server, session, draft } = setup();
    await session.refresh();
    const pending = draft("canary-body");
    await session.post(pending);
    server.responder = () => new Response(`canary-response ${pending.clientMsgId}`, { status: 200 });
    const errors = await Promise.all(
      [session.refresh(), session.post(pending)].map((p) => p.catch((error: unknown) => Bun.inspect(error))),
    );
    expect(errors).toHaveLength(2);
    for (const error of errors) {
      expect(error).toContain("live session: response");
      for (const secret of ["canary-body", "canary-response", pending.clientMsgId]) expect(error).not.toContain(secret);
    }
    expect(spies.flatMap((spy) => spy.mock.calls)).toEqual([]);
  } finally {
    for (const spy of spies) spy.mockRestore();
  }
});

describe("AI Bot の状態", () => {
  const load = async (reply: () => Response) => {
    const { server, session } = setup();
    server.responder = (request, serve) => (request.path === BOTS ? reply() : serve(request));
    return { session, refreshed: await failure(session.refresh()) };
  };

  test("404 なら空にして、つながったままにする", async () => {
    const { session } = await load(() => new Response('{"code":"not_found"}', { status: 404 }));
    expect(session.getSnapshot()).toMatchObject({ connection: "connected", botStatuses: [] });
  });

  test.each([[{}], [[{ member_id: "m-hal", working: "1", waiting: 0 }]], [[{ member_id: "m-hal", working: 1 }]]])(
    "契約の形でない応答 %j は受け入れない",
    async (body) => {
      const { session, refreshed } = await load(() => json(body));
      expect(refreshed).toEqual(["response", null]);
      expect(session.getSnapshot()).toMatchObject({ connection: "offline", botStatuses: [] });
    },
  );
});
