import { asReact, type Story, type StoryMeta } from "../../story";
import { MEMBERS } from "../../story-fixtures";
import { InfoPanel, type InfoPanelProps } from "./InfoPanel";

export default {
  component: asReact(InfoPanel),
  args: { locale: "ja", members: MEMBERS, aiStatuses: [{ memberId: "agent", working: 0, waiting: 0 }] },
} satisfies StoryMeta<InfoPanelProps>;

export const Default: Story<InfoPanelProps> = {};
const withStatus = (working: number, waiting: number) => ({ aiStatuses: [{ memberId: "agent", working, waiting }] });
export const AiWorking: Story<InfoPanelProps> = { args: withStatus(1, 0) };
export const AiWaiting: Story<InfoPanelProps> = { args: withStatus(0, 2) };
export const AiWorkingAndWaiting: Story<InfoPanelProps> = { args: withStatus(1, 2) };
export const English: Story<InfoPanelProps> = { args: { locale: "en", ...withStatus(1, 1) } };
export const PeopleOnly: Story<InfoPanelProps> = { args: { members: MEMBERS.filter(({ isAi }) => !isAi) } };
