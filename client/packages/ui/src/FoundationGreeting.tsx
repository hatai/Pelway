import { initialLocale, message, type Locale } from "@pelway/i18n";
import { Greeting } from "./Greeting";

export interface FoundationGreetingProps {
  locale?: Locale | undefined;
}

export interface FoundationGreetingText {
  title: string;
  message: string;
}

export function foundationGreetingText(locale: Locale): FoundationGreetingText {
  return {
    title: message(locale, "app-name"),
    message: message(locale, "app-foundation-ready"),
  };
}

export function FoundationGreeting({ locale = initialLocale(navigator.language) }: FoundationGreetingProps) {
  const text = foundationGreetingText(locale);
  return (
    <div lang={locale}>
      <Greeting title={text.title} message={text.message} />
    </div>
  );
}
