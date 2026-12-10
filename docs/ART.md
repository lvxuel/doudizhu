# 牌桌美术

## 当前资源

- `Sources/DoudizhuApp/Resources/art/characters.png`：三列透明人物图集，依次为青衣女性、戴帽地主叔叔、蓝衣青年。运行时按等宽三列读取；本人使用叔叔，左侧女性，右侧青年。
- `Sources/DoudizhuApp/Resources/art/courtyard.png`：庭院、蓝天远山、弧形木桌背景。

两张项目图片通过内置 image_gen 工具生成，参考用户要求的中国休闲斗地主风格，未使用API/CLI备用方式。生成后原图复制进项目，保留透明通道。

人物提示词：

> Use case: stylized-concept. Production game asset: a single transparent PNG sprite atlas with THREE DIFFERENT full-body Chinese countryside card-game characters in three equal-width vertical slots, arranged horizontally. Each character entirely inside its own third with generous transparent space between. Left: cheerful middle-aged Chinese woman with brown braided hair, teal blouse and red skirt holding playing cards. Center: friendly moustached Chinese landlord uncle in a tan fedora, round spectacles, burgundy traditional jacket holding blue-backed cards. Right: lively young Chinese male farmer with spiky brown hair, white headband and blue vest, holding cards. Chibi big heads, expressive large warm eyes, polished colorful 2.5D mobile Chinese casual card-game art, soft painted highlights, welcoming joyful faces. Three-quarter view facing slightly toward center, standing pose, visible from head to shoes. No text, no numbers, no interface, no circles, no background, no watermark. Same scale and baseline across all three columns. Actual transparent background.

场景提示词：

> Use case: stylized-concept. Production landscape background asset for a Chinese casual Dou Dizhu iPad game, 16:9 composition. Polished colorful 2.5D cartoon painted mobile game style. Sunny azure sky, fluffy clouds, distant green fields and mountains, traditional Chinese courtyard with elegant stone pillars and burgundy hanging banners at left and right edges, low balustrades and small stone lion statues. Large warm golden oval wooden card table filling bottom 55 percent of frame, rim curves toward viewer. Broad empty uncluttered table surface for legible cards/buttons. Upper middle vista open and spacious. Cheerful, inviting, saturated but not noisy. No people, no playing cards, no UI, no text, no lettering, no logos. All important decoration at edges; center and lower table clear.

## 扑克大小王

`Resources/cards/red_joker.png`、`black_joker.png` 使用SVG-cards的实际小丑牌插画。上游 https://github.com/yimyom/SVG-cards，版本 `972d9aaf1fa3e3d1007aeb016ced66f939e34f8f`，原始路径 `png/France/big/{red,black}_joker_big.png`。保留原仓库README与LGPL3许可证于THIRD_PARTY。牌面不用“大王/小王”字样，左侧竖排JOKER，语音与无障碍名称仍为大小王。
