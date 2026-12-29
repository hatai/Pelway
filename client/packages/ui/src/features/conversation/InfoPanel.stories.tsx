import { asReact, type Story, type StoryMeta } from "../../story";
import { MEMBERS } from "../../story-fixtures";
import { InfoPanel, type InfoPanelProps } from "./InfoPanel";

export default {
  component: asReact(InfoPanel),
  args: { locale: "ja", members: MEMBERS, aiWaiting: 0 },
} satisfies StoryMeta<InfoPanelProps>;

export const Default: Story<InfoPanelProps> = {};
export const AiWaiting: Story<InfoPanelProps> = { args: { aiWaiting: 2 } };
export const English: Story<InfoPanelProps> = { args: { locale: "en", aiWaiting: 1 } };
export const PeopleOnly: Story<InfoPanelProps> = { args: { members: MEMBERS.filter(({ isAi }) => !isAi) } };
