// 試験が振る舞いではなく写し・見た目・時刻・モジュールの差し替えに寄ることを止める、bun lint の規則。
// 規則の一覧と理由は client/README.md の「試験の書き方の lint」。fixture は scripts/test-hygiene-fixtures/。
import { staticStringText } from "./source-ast";

type LintNode = {
  readonly type: string;
  readonly parent?: LintNode;
  readonly [key: string]: unknown;
};

type Report = (descriptor: { node: LintNode; messageId: string }) => void;
type Context = { report: Report };
type Visitor = (node: LintNode) => void;
type Rule = {
  meta: { type: "problem"; messages: Record<string, string>; schema: [] };
  create: (context: Context) => Record<string, Visitor>;
};

function asNode(value: unknown): LintNode | undefined {
  if (typeof value !== "object" || value === null) return undefined;
  const node = value as { type?: unknown };
  return typeof node.type === "string" ? (value as LintNode) : undefined;
}

function child(node: LintNode, key: string): LintNode | undefined {
  return asNode(node[key]);
}

function children(node: LintNode, key: string): LintNode[] {
  const value = node[key];
  return Array.isArray(value) ? value.map(asNode).filter((item) => item !== undefined) : [];
}

function stringProperty(node: LintNode | undefined, key: string): string | undefined {
  const value = node?.[key];
  return typeof value === "string" ? value : undefined;
}

function numberProperty(node: LintNode | undefined, key: string): number | undefined {
  const value = node?.[key];
  return typeof value === "number" ? value : undefined;
}

function identifierName(node: LintNode | undefined): string | undefined {
  if (node?.type === "Identifier") return stringProperty(node, "name");
  if (node?.type === "Literal") return stringProperty(node, "value");
  return undefined;
}

function unwrap(node: LintNode | undefined): LintNode | undefined {
  let current = node;
  while (
    current?.type === "ChainExpression" ||
    current?.type === "TSAsExpression" ||
    current?.type === "TSTypeAssertion"
  ) {
    current = child(current, "expression");
  }
  return current;
}

function member(
  node: LintNode | undefined,
): { object: LintNode | undefined; property: string | undefined } | undefined {
  const expression = unwrap(node);
  if (expression?.type !== "MemberExpression") return undefined;
  const property = child(expression, "property");
  return { object: unwrap(child(expression, "object")), property: identifierName(property) };
}

function calledMethod(node: LintNode): { object: LintNode | undefined; property: string | undefined } | undefined {
  return member(child(node, "callee"));
}

function calledName(node: LintNode): string | undefined {
  const callee = unwrap(child(node, "callee"));
  return callee?.type === "Identifier" ? stringProperty(callee, "name") : undefined;
}

function literalNumber(node: LintNode | undefined): number | undefined {
  const expression = unwrap(node);
  return expression?.type === "Literal" ? numberProperty(expression, "value") : undefined;
}

function rule(messageId: string, message: string, visit: (context: Context) => Record<string, Visitor>): Rule {
  return { meta: { type: "problem", messages: { [messageId]: message }, schema: [] }, create: visit };
}

function methodCallRule(messageId: string, message: string, methods: readonly string[]): Rule {
  return rule(messageId, message, (context) => ({
    CallExpression(node) {
      const method = calledMethod(node)?.property;
      if (method !== undefined && methods.includes(method)) context.report({ node, messageId });
    },
  }));
}

function containsClassSelector(selector: string): boolean {
  let quote: string | null = null;
  let brackets = 0;
  let escaped = false;
  for (let index = 0; index < selector.length; index++) {
    const char = selector[index];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (char === "\\") {
      escaped = true;
      continue;
    }
    if (quote !== null) {
      if (char === quote) quote = null;
      continue;
    }
    if (char === '"' || char === "'") {
      quote = char;
      continue;
    }
    if (char === "[") brackets++;
    if (char === "]") brackets = Math.max(0, brackets - 1);
    if (brackets === 0 && char === ".") {
      const next = selector[index + 1];
      if (next !== undefined && !/\d/.test(next)) return true;
    }
  }
  return false;
}

function isTestCall(node: LintNode): boolean {
  const callee = unwrap(child(node, "callee"));
  const calleeMember = member(callee);
  const name = calledName(node) ?? calleeMember?.property;
  const object = identifierName(calleeMember?.object);
  if (name === "test" || name === "it" || object === "test" || object === "it") return true;
  return callee?.type === "CallExpression" && isTestCall(callee);
}

function insideTest(node: LintNode): boolean {
  let current = node.parent;
  while (current !== undefined) {
    if (current.type === "CallExpression" && isTestCall(current)) return true;
    if (current.type === "Program") return false;
    current = current.parent;
  }
  return false;
}

function isSetTimeoutCall(node: LintNode | undefined): boolean {
  if (node?.type !== "CallExpression") return false;
  const callee = unwrap(child(node, "callee"));
  return identifierName(callee) === "setTimeout" || member(callee)?.property === "setTimeout";
}

function timeoutIsFixed(node: LintNode): boolean {
  const args = children(node, "arguments");
  const delay = args[1];
  if (delay === undefined) return false;
  const value = literalNumber(delay);
  return value === undefined ? true : value > 0;
}

function someNode(node: LintNode | undefined, match: (node: LintNode) => boolean, seen = new Set<LintNode>()): boolean {
  if (node === undefined || seen.has(node)) return false;
  seen.add(node);
  if (match(node)) return true;
  for (const [key, value] of Object.entries(node)) {
    if (key === "parent") continue;
    const nodes = Array.isArray(value) ? value.map(asNode) : [asNode(value)];
    if (nodes.some((item) => someNode(item, match, seen))) return true;
  }
  return false;
}

function callUsesResolver(node: LintNode, resolvers: Set<string>): boolean {
  if (node.type !== "CallExpression") return false;
  const callee = identifierName(unwrap(child(node, "callee")));
  return callee !== undefined && resolvers.has(callee);
}

function functionResolvesPromise(node: LintNode, resolvers: Set<string>): boolean {
  return someNode(node, (item) => callUsesResolver(item, resolvers));
}

function promiseResolverNames(executor: LintNode): Set<string> {
  const names = new Set<string>();
  const first = identifierName(children(executor, "params")[0]);
  if (first === undefined) return names;
  names.add(first);
  const body = child(executor, "body");
  if (body?.type !== "BlockStatement") return names;
  let changed = true;
  while (changed) {
    changed = false;
    for (const statement of children(body, "body")) {
      if (statement.type !== "VariableDeclaration") continue;
      for (const declaration of children(statement, "declarations")) {
        const name = identifierName(child(declaration, "id"));
        const initial = unwrap(child(declaration, "init"));
        const initialName = identifierName(initial);
        const isResolver = initialName !== undefined && names.has(initialName);
        const isResolverFunction =
          (initial?.type === "ArrowFunctionExpression" || initial?.type === "FunctionExpression") &&
          functionResolvesPromise(initial, names);
        if (name !== undefined && (isResolver || isResolverFunction) && !names.has(name)) {
          names.add(name);
          changed = true;
        }
      }
    }
  }
  return names;
}

function timerResolvesPromise(timer: LintNode, resolvers: Set<string>): boolean {
  if (resolvers.size === 0) return false;
  const callback = unwrap(children(timer, "arguments")[0]);
  const callbackName = identifierName(callback);
  if (callbackName !== undefined && resolvers.has(callbackName)) return true;
  if (callback?.type !== "ArrowFunctionExpression" && callback?.type !== "FunctionExpression") return false;
  return someNode(callback, (node) => callUsesResolver(node, resolvers));
}

function isPromiseSleep(node: LintNode | undefined): boolean {
  const expression = unwrap(node);
  if (expression?.type !== "NewExpression") return false;
  if (identifierName(unwrap(child(expression, "callee"))) !== "Promise") return false;
  const executor = children(expression, "arguments")[0];
  if (executor === undefined) return false;
  const resolvers = promiseResolverNames(executor);
  return someNode(
    executor,
    (node) => isSetTimeoutCall(node) && timeoutIsFixed(node) && timerResolvesPromise(node, resolvers),
  );
}

function isBunSleep(node: LintNode | undefined): boolean {
  if (node?.type !== "CallExpression") return false;
  const method = calledMethod(node);
  if (method?.property !== "sleep" || identifierName(method.object) !== "Bun") return false;
  const delay = children(node, "arguments")[0];
  return delay !== undefined && literalNumber(delay) !== 0;
}

const noSnapshotTests = methodCallRule("snapshot", "スナップショットではなく、振る舞いに関わる値を直接確かめる", [
  "toMatchSnapshot",
  "toMatchInlineSnapshot",
  "toMatchFileSnapshot",
  "toThrowErrorMatchingSnapshot",
  "toThrowErrorMatchingInlineSnapshot",
]);

const noTestIdQueries = rule("testId", "data-testid ではなく、role・名前・ラベルで見つける", (context) => ({
  CallExpression(node) {
    const method = calledMethod(node)?.property ?? calledName(node);
    if (
      method !== undefined &&
      [
        "getByTestId",
        "queryByTestId",
        "findByTestId",
        "getAllByTestId",
        "queryAllByTestId",
        "findAllByTestId",
      ].includes(method)
    )
      context.report({ node, messageId: "testId" });
  },
}));

const noInnerHtmlAssertions = rule(
  "innerHtml",
  "innerHTML/outerHTML ではなく、画面に見える文字と要素で確かめる",
  (context) => ({
    CallExpression(node) {
      if (calledName(node) !== "expect") return;
      const html = member(children(node, "arguments")[0])?.property;
      if (html === "innerHTML" || html === "outerHTML") context.report({ node, messageId: "innerHtml" });
    },
  }),
);

const noClassAssertions = methodCallRule(
  "classAssertion",
  "CSS クラスではなく、そのクラスが生む振る舞いか Storybook の見た目で確かめる",
  ["toHaveClass"],
);

const noClassSelectorQueries = rule(
  "classSelector",
  "CSS クラスで要素を探さず、role・名前・ラベルで見つける",
  (context) => ({
    CallExpression(node) {
      const method = calledMethod(node)?.property;
      if (method !== "querySelector" && method !== "querySelectorAll" && method !== "closest") return;
      const selector = staticStringText(children(node, "arguments")[0]);
      if (selector !== undefined && containsClassSelector(selector))
        context.report({ node, messageId: "classSelector" });
    },
  }),
);

const noSleepInTests = rule("sleep", "固定時間ではなく、見える条件・要求の完了・制御したタイマーで待つ", (context) => ({
  AwaitExpression(node) {
    if (!insideTest(node)) return;
    const expression = unwrap(child(node, "argument"));
    if (isPromiseSleep(expression) || isBunSleep(expression)) context.report({ node, messageId: "sleep" });
  },
}));

const noModuleMocking = rule("moduleMock", "モジュールを差し替えず、依存を渡すか忠実な偽物を使う", (context) => ({
  CallExpression(node) {
    const method = calledMethod(node);
    const object = identifierName(method?.object);
    const property = method?.property;
    const forbidden =
      (object === "mock" && (property === "module" || property === "unstable_mockModule")) ||
      ((object === "vi" || object === "jest") &&
        (property === "mock" || property === "doMock" || property === "unstable_mockModule"));
    if (forbidden) context.report({ node, messageId: "moduleMock" });
  },
}));

export default {
  meta: { name: "pelway-test" },
  rules: {
    "no-class-assertions": noClassAssertions,
    "no-class-selector-queries": noClassSelectorQueries,
    "no-inner-html-assertions": noInnerHtmlAssertions,
    "no-module-mocking": noModuleMocking,
    "no-sleep-in-tests": noSleepInTests,
    "no-snapshot-tests": noSnapshotTests,
    "no-testid-queries": noTestIdQueries,
  },
};
