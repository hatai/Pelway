import { asReact, type ComponentProps, type Story, type StoryMeta } from "../../story";
import { AiBadge } from "./identity";

type Props = ComponentProps<typeof AiBadge>;

export default { component: asReact(AiBadge), args: { locale: "ja" } } satisfies StoryMeta<Props>;

export const Default: Story<Props> = {};
