export function devLocaleOverride(
  env: Readonly<Record<string, string | undefined>>,
  isPackaged: boolean,
): string | undefined {
  if (isPackaged) return undefined;
  const locale = env["PELWAY_UI_LOCALE"]?.trim();
  if (locale === undefined || locale === "") return undefined;
  if (!/^(?:ja|en)(?:-[A-Za-z0-9]{2,8})*$/.test(locale)) return undefined;
  return locale;
}
