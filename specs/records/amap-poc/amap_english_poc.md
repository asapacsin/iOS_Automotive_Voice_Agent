# 高德 English-mode POC (amap-poc)

Calls: 70. Requests as the app sends them in English mode (F-26 §5 items 8-10).

## Verdict

English mode works on 高德 for all four uses in this run (70 calls, 2026-12-13); the trip name check is the only thing that breaks.

- **(A) Place search names: works.** 27/27 answered; top name with no Han character 27/27; top address with no Han character 27/27; same top POI as Chinese mode 27/27.
- **(B) Nearby search: works.** 5/5 answered; names with a Han character 0/25. Some names carry vendor noise (e.g. "SilverFlow Yinliu Coffee & Beiguo ( (Guomao Branch) )").
- **(C) Where am I: works.** 6/6 answered; address or road with a Han character 0/6.
- **(D) Turn-by-turn sentences: works.** 5/5 routes with steps, 110 steps, `cost` 5/5, polyline 110/110; Han characters in action 0, assistant_action 0, road_name 0, instruction 0. Wording nit: assistant actions are spoken verbatim, giving "then leaving the ferry".
- **Trip name check: T-095f blocker confirmed, candidate fix holds.** §77 check on the English name passes 0/27; on the Chinese name of the same POI id it passes 27/27 (Chinese mode today 27/27).

Device behaviour (TTS of these sentences, in-car run) is not covered here and stays NOT_VERIFIED.

## A. Place text search `/v3/place/text` (zh keyword, `language=en`)

- Answered: 27/27 (100%)
- Top name has no Han character (English or pinyin): 27/27 (100%)
- Top address has no Han character: 27/27 (100%)
- Same top POI as Chinese mode (`language` does not change ranking): 27/27 (100%)
- Trip name check §77 (≥0.75), Chinese mode today: 27/27 (100%)
- Trip name check on the **English** name (English mode today, the T-095f blocker): 0/27 (0%)
- Trip name check on the **Chinese name of the same POI id** (candidate fix): 27/27 (100%)

| City | Query | Chinese top | English top | English address | Same POI | Check en / fix |
|---|---|---|---|---|---|---|
| 北京 | 故宫博物院 | 故宫博物院 | The Palace Museum | No.4, Jingshan Front Street | yes | ✗ / ✓ |
| 北京 | 八达岭长城 | 八达岭长城 | The Great Wall at Badaling | Xican Road No.97 | yes | ✗ / ✓ |
| 北京 | 南锣鼓巷 | 南锣鼓巷 | South Luogu Lane | Jiaodaokou Residential District South Street (South Luogu Lane Subway Station E Northwest Koupang) | yes | ✗ / ✓ |
| 北京 | 首都国际机场 | 北京首都国际机场 | Beijing Capital International Airport | Capital Airport Road No.11 | yes | ✗ / ✓ |
| 上海 | 外滩 | 外滩 | The Bund | Zhongshan East 1st Road No.411 | yes | ✗ / ✓ |
| 上海 | 豫园 | 上海豫园 | Shanghai Yuyuan | No.168, Fuyou Road | yes | ✗ / ✓ |
| 上海 | 上海虹桥站 | 上海虹桥站 | Shanghai Hongqiao Railway Station | Xinhong Residential District No.1500, Shengui Road | yes | ✗ / ✓ |
| 杭州 | 西湖 | 杭州西湖风景名胜区 | Hangzhou West Lake Scenery Spot | Xihu Residential District No.1, Longjing Road | yes | ✗ / ✓ |
| 杭州 | 灵隐寺 | 灵隐寺 | Lingyin Temple | No.1, Fayun Long | yes | ✗ / ✓ |
| 广州 | 广州塔 | 广州塔 | Canton Tower | No.222, Yuejiang West Road | yes | ✗ / ✓ |
| 广州 | 陈家祠 | 陈家祠(地铁站) | Chen Clan Academy (Subway Station) | Liwan | yes | ✗ / ✓ |
| 成都 | 宽窄巷子 | 宽窄巷子景区 | Kuan Alley and Zhai Alley Scenic Area | Shaocheng Residential District Kuan Alley and Zhai Alley, Jinhe Crossing | yes | ✗ / ✓ |
| 成都 | 成都大熊猫繁育研究基地 | 成都大熊猫繁育研究基地 | Chengdu Research Base of Giant Panda Breeding | No.1375, Xiongmao Avenue | yes | ✗ / ✓ |
| 西安 | 秦始皇兵马俑博物馆 | 秦始皇兵马俑博物馆 | Museum of the Terra-cotta Warriors and Horses of Qin Shihuang | Qinling North Road | yes | ✗ / ✓ |
| 深圳 | 世界之窗 | 深圳世界之窗 | Shenzhen Window of the World | No.9037, Shennan Avenue (Window of the World Subway Station Beside) | yes | ✗ / ✓ |
| 珠海 | 珠海站 | 珠海站 | Zhuhai Railway Station | Changsheng Road No.5 | yes | ✗ / ✓ |
| 珠海 | 华发商都 | 珠海华发商都 | Zhuhai Huafa Shopping Center | Zhuhai Avenue No.8 | yes | ✗ / ✓ |
| 珠海 | 长隆海洋王国 | 长隆海洋王国 | Chimelong Oceankingdom | Changlong Avenue | yes | ✗ / ✓ |
| 厦门 | 鼓浪屿 | 鼓浪屿 | Gulangyu | Siming | yes | ✗ / ✓ |
| 南京 | 中山陵 | 中山陵景区 | Zhongshan Mountain Scenic Area | No.7, Shixiang Road | yes | ✗ / ✓ |
| 苏州 | 拙政园 | 拙政园 | Humble Administrator Garden | No.178, Northeast Street | yes | ✗ / ✓ |
| 重庆 | 洪崖洞 | 洪崖洞民俗风貌区 | Hongyadong Folk Custom Scene Area | No.88, Binjiang Road, Jialingjiang (Xiaoshizi Subway Station Entrance & Exit 9 Pedestrian 430 Meters) | yes | ✗ / ✓ |
| 天津 | 天津之眼 | 天津之眼 | The Tientsin Eye | Above Yongle Bridge, Sancha Estuary | yes | ✗ / ✓ |
| 青岛 | 栈桥 | 栈桥景区 | Zhanqiao Scenic Area | Taiping Road No.12 (Qingdao Railway Station Subway Station Entrance & Exit G Pedestrian 320 Meters) | yes | ✗ / ✓ |
| 珠海 | 海底捞 | 海底捞火锅(扬名广场夜宵主题店) | Haidilao Hot Pot (Yangming Plaza Night Snack Theme Branch) | Yangming Plaza Phase 2 Building 8 No. L8001, L8008 | yes | ✗ / ✓ |
| 澳门 | 大三巴牌坊 | 大三巴牌坊(暂停开放) | Ruins of St. Paul(Closed) | Calcada de S. Paulo | yes | ✗ / ✓ |
| 澳门 | 澳门旅游塔 | 澳门旅游塔 | Macau Tower | Macau Largo da Torre de Macau | yes | ✗ / ✓ |

## B. Around search `/v3/place/around` (`language=en`)

- Answered: 5/5 (100%); names with a Han character: 0/25 (0%)

- 珠海 拱北 加油站: Sinopec Gongbei Filling Station · Zhuhai Yuehai Middle Road Filling Station · Sinopec Yuehai Filling Station · Sinopec Gangchang Filling Station · PetroChina Lanpu Filling Station
- 珠海 拱北 停车场: PICC Mansion Parking Lot · Yijian Haoting Holiday Hotel East Parking Lot · Milan Lido Courts Parking Lot · Yijian Abalone & Shark Fin Seafood Chengxingzheng Office Building Parking Lot · Parking Lot (Zhuping Road)
- 北京 国贸 咖啡: Ruixing Coffee (Guomao Station Shop) · BACHA Coffee Basha Coffee (Beijing International Trade Shangcheng Branch) · Peet's Coffee Peet's Coffee (Guomao Branch) · Ralph's Coffee (Beijing China World Trade Center Branch) · SilverFlow Yinliu Coffee & Beiguo ( (Guomao Branch) )
- 上海 人民广场 加油站: Sinopec Chengdu Road Filling Station · Sinopec Datian Road Filling Station · Sinopec Filling Station (Renmin Road) · Shanghai Joy City - Tianmao Filling Station (Shanghai Jing'an Joy City North Block Shop) · Sinopec Changle Filling Station
- 深圳 福田 充电站: Southern Power Grid EV Charging Station (Nanwang Motor-driven Citizen Center V2G Demonstrate Charging Station) · Wattsaving Neighbourhood Sharing EV Charging Station (Chenxiansheng) · BYD EV Charging Station (Citizen Square East Area) · Xindiantu EV Charging Station (Kunlun Wangdian Charging Station Lianhuashan Park West Gate Charging Station) · Kunlun i-Charge EV Charging Station (Zhongshiyoushenzhen Futian Shenzhen Library Manchong Station)

## C. Where am I `/v3/geocode/regeo` (`language=en`)

- Answered: 6/6 (100%); address or road with a Han character: 0/6 (0%)

- 北京 天安门: Tian'anmen Tian'anmen Rostrum-Gate Tower Beijing Dongcheng (road: Nanheyan Street)
- 上海 外滩: Waitan Tunnel Huangpu Park Shanghai Huangpu (road: Zhongshan East 1st Road)
- 珠海 情侣路: NO. Building No.2-7 Renmin East Road Zhuhai People's Government Guangdong Zhuhai Xiangzhou (road: Renmin East Road)
- 杭州 西湖: Xihu Hangzhou West Lake Scenery Spot Zhejiang Hangzhou Xihu (road: Nanshan Road)
- 广州 天河: Flower City Square Mall of the World Guangdong Guangzhou Tianhe (road: Huacheng Avenue)
- G4 高速 (rural): Zhongkengcun Villagers' Committee Zhongkeng School Guangdong Dongguan (road: Dayuan 1st Alley)

## D. Turn-by-turn `/v5/direction/driving` (`language=en`, `show_fields=cost,navi,polyline`)

- Routes answered with steps: 5/5 (100%); steps: 110; `cost` present: 5/5 (100%); steps with polyline: 110/110 (100%)
- Steps with a Han character — action: 0, assistant_action: 0, road_name: 0 (item 8 speaks these as pinyin / 「continue」), instruction: 0

### 珠海站 → 长隆海洋王国 (24 steps)

Actions: Continue straight, Enter the roundabout, Exit the roundabout, Keep left, Keep right, Turn left, Turn right

Assistant actions: Arrival at destination, Enter the ramp, Enter the tunnel, Follow the main road, Turn right around the roundabout

Roads left in Chinese: none

Sentences the app would build (first 6):

1. In 110 metres, turn left.
1. In 30 metres, turn right.
1. In 60 metres, turn right.
1. In 40 metres, keep right.
1. In 150 metres, turn right.
1. In 110 metres, turn left onto Guihua South Road.

高德's own `instruction` (not spoken, for comparison): Drive SouthEast along for 108 Meters, Turn left / Drive East along for 31 Meters, Turn right / Drive South along for 60 Meters, Turn right

### 北京 国贸 → 首都机场 T3 (19 steps)

Actions: Continue straight, Keep left, Keep right, Slow down, Turn left, Turn right

Assistant actions: Arrival at Toll Station, Arrival at destination, Enter the left side of the road, Enter the main road, Enter the middle fork, Enter the ramp

Roads left in Chinese: none

Sentences the app would build (first 6):

1. In 250 metres, turn right onto Jianguomen Outer Street Side Road.
1. In 30 metres, turn right onto Jintong East Road.
1. In 350 metres, keep left onto Jintong East Road.
1. In 160 metres, turn right onto Jintong East Road.
1. In 320 metres, turn left onto Guanghua Road.
1. In 240 metres, keep left onto Side Road of E. 3rd Ring Road Middle, then enter the main road.

高德's own `instruction` (not spoken, for comparison): Drive West along Jianguomen Outer Street Side Road for 246 Meters, Turn right / Drive West along Jintong East Road for 33 Meters, Turn right / Drive North along Jintong East Road for 349 Meters, Keep left

### 上海 人民广场 → 虹桥站 (17 steps)

Actions: Continue straight, Keep left, Keep right, Make a U-turn, Turn left, Turn right

Assistant actions: Arrival at destination, Enter the left side of the road, Enter the main road, Enter the middle fork, Enter the ramp, Enter the tunnel, Follow the main road

Roads left in Chinese: none

Sentences the app would build (first 6):

1. In 40 metres, turn left.
1. In 80 metres, turn left.
1. In 130 metres, turn right, then enter the main road.
1. In 200 metres, turn left onto Renmin Avenue.
1. In 250 metres, turn right onto Huangpi North Road, then enter the main road.
1. In 1.3 kilometres, continue straight onto Yan'an East Road, then enter the middle fork.

高德's own `instruction` (not spoken, for comparison): Drive West along for 43 Meters, Turn left / Drive WestSouth along for 77 Meters, Turn left / Drive SouthEast along for 127 Meters, Turn right and Enter the main road

### 广州塔 → 白云机场 (26 steps)

Actions: Continue straight, Keep left, Keep right, Slow down, Turn right

Assistant actions: Arrival at Toll Station, Arrival at destination, Enter the ramp, Enter the right fork, Enter the tunnel, Follow the main road

Roads left in Chinese: none

Sentences the app would build (first 6):

1. In 1.3 kilometres, keep left onto Binjiang East Road.
1. In 210 metres, continue straight onto Yuejiang West Road, then enter the tunnel.
1. In 1.4 kilometres, turn right onto Modiesha Tunnel.
1. In 580 metres, keep left onto Nanfeng East Road.
1. In 390 metres, turn right onto Nanfeng East Road.
1. In 30 metres, turn right onto Nanfeng East Road.

高德's own `instruction` (not spoken, for comparison): Drive East along Binjiang East Road through Yuejiang West Road for 1.3 Kilometers, Keep left / Drive East along Yuejiang West Road for 212 Meters, Continue straight and Enter the tunnel / Drive East along Modiesha Tunnel through Yuejiang West Road for 1.4 Kilometers, Turn right

### 杭州 西湖 → 灵隐寺 (24 steps)

Actions: Continue straight, Keep left, Keep right, Turn left, Turn right

Assistant actions: Arrival at destination, Enter ferry, Enter the right side of the road, Leaving the ferry

Roads left in Chinese: none

Sentences the app would build (first 6):

1. In 460 metres, continue straight, then leaving the ferry.
1. In 10 metres, turn left.
1. In 300 metres, keep right.
1. In 70 metres, turn left, then enter the right side of the road.
1. In 40 metres, continue straight, then enter ferry.
1. In 730 metres, continue straight, then leaving the ferry.

高德's own `instruction` (not spoken, for comparison): Drive WestSouth along for 456 Meters, Continue straight and Leaving the ferry / Drive West along for 6 Meters, Turn left / Drive West along for 299 Meters, Keep right

