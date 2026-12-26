//! `clippy.toml` の禁止が効いていることを、`mise run clippy` で確かめるコード。
//!
//! Clippy は、解決できないパスの禁止を警告だけで無視する。禁止した呼び出しを `#[expect]`
//! 付きで 1 つずつ置くと、禁止が効かないときに `unfulfilled_lint_expectations` で落ちる。
//! この crate に置くのは、reqwest と tokio の両方を既に使っているため。

#[test]
fn every_ban_is_in_effect() {
    // 参照するだけで、呼び出さない。
    #[expect(clippy::disallowed_methods, reason = "禁止が効いていることの確認")]
    let _ = reqwest::Client::new;
    #[expect(clippy::disallowed_methods, reason = "禁止が効いていることの確認")]
    let _ = reqwest::Client::builder;
    #[expect(clippy::disallowed_methods, reason = "禁止が効いていることの確認")]
    let _ = reqwest::ClientBuilder::new;
    #[expect(clippy::disallowed_methods, reason = "禁止が効いていることの確認")]
    let _ = reqwest::get::<&str>;
    #[expect(clippy::disallowed_methods, reason = "禁止が効いていることの確認")]
    let _ = tokio::sync::mpsc::unbounded_channel::<()>;

    #[expect(clippy::disallowed_macros, reason = "禁止が効いていることの確認")]
    let _ = || dbg!(1);
    #[expect(clippy::disallowed_macros, reason = "禁止が効いていることの確認")]
    let _ = || -> u8 { todo!() };
    #[expect(clippy::disallowed_macros, reason = "禁止が効いていることの確認")]
    let _ = || -> u8 { unimplemented!() };
}
