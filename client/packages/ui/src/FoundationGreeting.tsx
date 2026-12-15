import { initialLocale, message, type Locale } from "@pelway/i18n";
import { Greeting } from "./Greeting";

export interface FoundationGreetingProps {
  locale?: Locale | undefined;
}

export function FoundationGreeting({ locale = initialLocale(navigator.language) }: FoundationGreetingProps) {
  return <Greeting title={message(locale, "app-name")} message={message(locale, "app-foundation-ready")} />;
}
