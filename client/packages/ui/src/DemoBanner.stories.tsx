import { DemoBanner } from "./DemoBanner";
import { asReact, type ComponentProps, type Story, type StoryMeta } from "./story";

type Props = ComponentProps<typeof DemoBanner>;

export default {
  component: asReact(DemoBanner),
  args: { locale: "ja", isScriptMode: false },
} satisfies StoryMeta<Props>;

export const Japanese: Story<Props> = {};
export const English: Story<Props> = { args: { locale: "en" } };
export const ScriptMode: Story<Props> = { args: { isScriptMode: true } };
export const ScriptModeEnglish: Story<Props> = { args: { locale: "en", isScriptMode: true } };
