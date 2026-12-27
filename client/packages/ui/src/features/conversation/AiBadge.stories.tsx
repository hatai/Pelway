import type { ComponentProps, Story, StoryMeta } from "../../story";
import { AiBadge } from "./identity";

type Props = ComponentProps<typeof AiBadge>;

export default { component: AiBadge, args: { locale: "ja" } } satisfies StoryMeta<Props>;

export const Default: Story<Props> = {};
