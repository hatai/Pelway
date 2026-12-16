import { FoundationGreeting, type FoundationGreetingProps } from "@pelway/ui";

export interface AppProps {
  locale?: FoundationGreetingProps["locale"];
}

export function App({ locale }: AppProps = {}) {
  return <FoundationGreeting locale={locale} />;
}
