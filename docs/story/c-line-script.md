# C 線《霧港》完整劇本 v1 — 25 事件 + 3 結局（雙語，轉錄規格內嵌）

> 格式：每事件含 id / art（插圖 prompt 種子）/ 敘事 zh+en / 選項（機制標注）。
> 轉錄規則：文字進 translations（`<id>.text`、`<id>.choice_<cid>`）；機制進 events.json。
> 資源基準：開局 HP70/SAN50（局外成長另計）。旗標用 snake_case。道具：whiskey, brass_key, diary, salt_charm, ferry_ticket。

## 第一幕：異樣

### 1. ev_dock（開場・主幹）
art: 濃霧渡輪碼頭，一盞孤燈，七張啟事釘在木板牆
zh: 渡輪在你身後退回霧裡。碼頭木板牆上釘著七張失蹤啟事，漿糊還新——第七張的照片，是你妹妹。
en: The ferry slips back into the fog behind you. Seven missing-person notices are nailed to the pier wall, the paste still fresh — the photograph on the seventh is your sister.
- a) 撕下啟事收好 / Take the seventh notice → flag:sister_notice, goto ev_streets
- b) 沿著漿糊未乾的痕跡找貼啟事的人 / Follow the fresh paste stains → san:-3, flag:knows_poster, goto ev_streets
- c) 先到旅店安頓 / Head for the inn first → goto ev_inn

### 2. ev_inn（旅店老闆・主幹）【樣卡#03 定稿】
art: 昏暗旅店櫃檯，男人擦著杯子，身後鑰匙牆缺一格
zh: 櫃檯後的男人在你報出妹妹的名字時，擦杯子的手停了半拍。「七號房。退房沒帶走東西。」他把鑰匙推過來，眼睛始終沒離開你身後的門。
en: The innkeeper's polishing hand stalls for half a beat at your sister's name. "Room seven. Checked out. Left her things." He slides the key across without once taking his eyes off the door behind you.
- a) 直接上樓 / Go straight up → item:brass_key, goto ev_room7
- b) 逼問那半拍的停頓 / Press him about that half-beat 【san_min:30】→ san:-3, flag:innkeeper_hint, item:brass_key, goto ev_room7
- c) 請他喝一杯 / Buy him a drink 【item:whiskey 消耗】→ remove_item:whiskey, flag:innkeeper_hint, item:brass_key, goto ev_room7

### 3. ev_streets（鎮上打聽・主幹）
art: 霧中街道，行人成剪影，雜貨行櫥窗透出黃光
zh: 灰澳的街道在霧裡只剩輪廓。行人放慢腳步繞開你，像繞開一灘水。只有雜貨行的燈還亮著。
en: Grey Cove's streets are outlines in the fog. Passers-by slow and curve around you the way one avoids standing water. Only the chandlery's light is on.
- a) 進雜貨行 / Enter the chandlery → goto ev_chandlery
- b) 攔住一個行人 / Stop one of the walkers → san:-2, flag:heard_singing, goto ev_followed（v1.1 改接：回旅店路上被跟蹤，危機事件自會收回 ev_inn）
- c) 跟著繞開你的人走 / Follow the ones avoiding you 【san_max:20 洞見】→ flag:knows_procession_route, goto ev_church
- d) 進打烊前的酒館 / Slip into the tavern before it closes → goto ev_barkeep（v1.1 新增入口）

### 4. ev_chandlery（雜貨行・支線）
art: 貨架擁擠的雜貨行，櫃檯下壓著泛黃船班表
zh: 雜貨行老闆娘的笑容練習過。船班表壓在櫃檯玻璃下，回程那欄被人用指甲劃掉了。
en: The chandler's smile is a rehearsed one. Under the counter glass lies the ferry timetable; the return column has been scored out by a fingernail.
- a) 買威士忌 / Buy whiskey → item:whiskey, goto ev_streets2_hub? （轉錄注：goto ev_church）
- b) 買回程船票 / Buy a return ticket → item:ferry_ticket, san:+2, goto ev_church
- c) 問被劃掉的船班 / Ask about the scored-out column → san:-4, flag:no_way_back, goto ev_mob（v1.1 改接：問了不該問的，出門就被圍堵）

### 5. ev_room7（七號房・主幹）【樣卡#07 定稿】【requires: item:brass_key（無鑰匙不出現——由 goto 結構保證，轉錄注：僅 ev_inn 各選項可達】
art: 過分整潔的房間，枕頭下露出半本日記
zh: 房間乾淨得像從沒住過人。只有枕頭下壓著半本日記——前半是妹妹的字跡；後半也是她的字跡，但不是她會寫的東西。
en: The room is clean the way no lived-in room is. Under the pillow, half a diary — the first half in your sister's hand; the second half in her hand too, but not in anything she would ever write.
- a) 只讀前半 / Read only the first half → item:diary, goto ev_streets
- b) 一口氣讀完 / Read it through → san:-8, item:diary, flag:seen_truth, goto ev_streets
- c) 把日記燒掉 / Burn it → san:+10, flag:diary_burned, goto ev_streets

## 第二幕：下沉

### 6. ev_church（廢教堂・主幹）
art: 塌了半邊塔樓的石教堂，門縫透出鹽的白痕
zh: 教堂在鎮的高處，塔樓塌了一半，沒人修。門縫裡滲出白色的痕跡——不是灰，你舔了指尖才確定是鹽。
en: The church sits above the town, half its tower down, never mended. A white residue seeps from under its door — not ash; you touch a finger to your tongue to be sure. Salt.
- a) 推門進去 / Push inside → goto ev_crypt
- b) 繞到墓園 / Circle to the graveyard → goto ev_graveyard
- c) 下坡往潮間帶 / Down to the tideline → goto ev_tidal_stairs
- d) 天黑了，回鎮上 / Night falls — back into town 【requires flag:seen_truth】→ goto ev_procession（v1.1 新增：二幕收束點，見過真相後夜歸必遇遊行）

### 7. ev_crypt（教堂地下室・支線）
art: 地下室石階，鹽畫的環狀符號，燭淚成堆
zh: 地下室的地板上，鹽畫的環一圈套著一圈，中心的位置空著，尺寸剛好躺得下一個人。燭淚堆得像小墳。
en: On the crypt floor, rings of salt nest one inside another around an empty centre — sized, exactly, for a person to lie down in. The candle wax has heaped itself into little graves.
- a) 量那個空位 / Measure the empty centre → san:-6, flag:seen_truth, goto ev_church
- b) 刮一把鹽帶走 / Scrape up a handful of salt → item:salt_charm, goto ev_church
- c) 不碰任何東西退出去 / Back out touching nothing → goto ev_church

### 8. ev_graveyard（墓園翻檢・支線）
art: 傾斜墓碑間新翻的土，一只沾泥的女式手錶
zh: 最新的一座墳沒有碑。土是這幾天翻的，雨還沒來得及把它拍實。土裡露出半只女式手錶——不是妹妹的。你認得的話會更好受一點。
en: The newest grave has no stone. The soil is days-fresh, not yet rained flat. Half a woman's wristwatch shows through — not your sister's. It would hurt less if it were one you knew.
- a) 挖 / Dig → hp:-5, san:-4, flag:seen_truth, goto ev_church
- b) 把手錶按回土裡 / Press the watch back under → san:-2, goto ev_church
- c) 為她唸一段禱文 / Say a prayer over her → san:+5, flag:prayed（轉錄注：san 上限 50 生效）, goto ev_church

### 9. ev_tidal_stairs（潮間帶石階・主幹）
art: 退潮露出的黑石階沒入海中，階面刻痕被海磨圓
zh: 退潮把一段石階讓了出來，一路沒進海裡。階面上的刻痕被海水磨了不知多少年，圓得像是長出來的。這不是人走的樓梯——是給上來的東西走的。
en: The ebb has surrendered a stair of black stone, running down into the sea. Its carvings are worn round as grown things. This is not a stair for walking down — it is a stair for something walking up.
- a) 沿階而下 / Descend → goto ev_wreck
- b) 記下潮汐時間再走 / Note the tide and leave → flag:knows_tide, goto ev_church
- c) 在階上等到漲潮 / Wait on the stair for the flood 【san_max:20 洞見】→ san:-5, flag:watcher_met, goto ev_watcher
- d) 沿退潮線找那間鹽殼歪屋 / Follow the tideline to the salt-crusted hut → goto ev_witch（v1.1 新增入口：女巫住退潮線以下，見骨架）

### 10. ev_wreck（藤壺殘骸・支線）
art: 卡在礁石間的小漁船殘骸，整片藤壺覆殼，船名牌半毀
zh: 一艘小漁船卡在礁縫裡，船身覆滿藤壺，厚得像鎧甲。船名牌只剩三個字母。你妹妹的信裡提過這艘船——她說她付錢搭它出過海。
en: A small fishing boat is wedged in the reef, armoured thick with barnacles. Three letters left on the nameplate. Your sister's letter mentioned this boat — she paid its owner to take her out.
- a) 撬開船艙 / Pry open the cabin → hp:-6, flag:seen_truth, goto ev_tide_trap（v1.1 改接：撬艙耗時，漲潮把你困在階上）
- b) 抄下殘存的字母 / Copy the letters → flag:boat_name, goto ev_tidal_stairs
- c) 潮聲裡聽出敲擊的節奏 / Hear the knocking under the tide 【san_max:15 洞見】→ san:-6, flag:heard_knocking, goto ev_tidal_stairs

### 11. ev_watcher（深潛者窺視・支線）
art: 浪間一顆不眨的圓眼與人形輪廓，霧為幕
zh: 浪退下去的空檔，你看見它站在水裡看你。不游、不沉、不動。它的眼睛不會眨，於是你也忘了眨，直到下一波浪把你們隔開。
en: In the gap between waves it stands in the water, watching you. Not swimming, not sinking, not moving. Its eyes do not blink, so you forget to blink, until the next wave draws the curtain.
- a) 退回岸上 / Back away to shore → san:-5, goto ev_church
- b) 舉起妹妹的照片 / Hold up your sister's photograph 【requires flag:sister_notice】→ san:-4, flag:watcher_knows, goto ev_church
- c) 對它點頭 / Nod to it 【san_max:15 洞見】→ flag:sea_pact, goto ev_church

### 12. ev_witch（鹽漬女巫・支線）【樣卡#12 定稿】
art: 退潮線下的歪屋，牆面鹽晶排列成非文字的字
zh: 她住在退潮線以下的屋子，牆上的鹽晶排成你看不懂的字。「情報有價。」她敲敲自己的太陽穴，「我只收這裡面的東西。」
en: She lives below the tideline, her walls crusted with salt in an alphabet that refuses to be read. "Answers cost." She taps her own temple. "And I only take coin from in here."
- a) 付錢 / Pay her price → san:-6, flag:witch_truth（教團與大潮之夜情報）, goto ev_church
- b) 討價還價 / Haggle 【san_max:20 洞見】→ flag:witch_truth, flag:witch_feared, goto ev_church
- c) 離開 / Leave → goto ev_church

### 13. ev_barkeep（酒館夜話・支線）
art: 打烊前的酒館，最後一個醉客盯著杯底
zh: 打烊前的酒館只剩一個醉客。「別在鎮上唱歌，」他對著杯底說，「不管那旋律多耳熟。你一唱，它們就知道你聽得見了。」
en: One drunk left before closing. "Don't sing in this town," he tells the bottom of his glass. "However familiar the tune gets. The moment you sing along, they know you can hear it."
- a) 請他續杯換故事 /Another round for the story 【item:whiskey 消耗】→ remove_item:whiskey, flag:knows_procession_route, goto ev_streets
- b) 問他妹妹的事 / Ask about your sister → san:-3, flag:heard_singing, goto ev_streets
- c) 走人 / Leave him to it → goto ev_streets

### 14. ev_followed（被跟蹤・危機）
art: 霧中身後三個等距站立的剪影，路燈次第熄滅
zh: 回旅店的路上路燈一盞盞熄掉。你身後有三個影子，保持著完全相同的距離——你停，它們停；你數自己的心跳，它們也在數。
en: The streetlamps go out one by one on the way back. Three silhouettes keep perfectly equal distance behind you — you stop, they stop; you count your heartbeats, and they count along.
- a) 跑 / Run → hp:-4, goto ev_inn
- b) 轉身面對 / Turn and face them → san:-7, flag:seen_truth, goto ev_inn
- c) 學它們站定不動 / Stand as still as they do 【san_max:20 洞見】→ flag:passed_as_one, goto ev_inn

### 15. ev_procession（夜半歌聲・危機）【樣卡#19 定稿】
art: 提燈的鎮民隊伍走向碼頭，窗戶裡溢出同一首歌
zh: 歌聲不是從海上來的，是從每一扇窗戶裡。鎮民提著燈走向碼頭，腳步整齊得不像人。你妹妹的聲音也在裡面。
en: The singing is not coming from the sea. It is coming from every window. Lantern-bearing townsfolk file toward the pier, their steps too even to be human. Your sister's voice is in the chorus.
- a) 躲進暗巷 / Press into an alley → hp:-5, goto ev_shore_night
- b) 跟在隊伍末尾 / Trail the procession → san:-7, flag:knows_procession_route, goto ev_shore_night
- c) 加入合唱 / Join the singing 【san_max:15 洞見】→ san:-10, flag:sang_along, goto ev_sea_cave
- d) 唱走音打斷它 / Sing it wrong on purpose 【requires flag:heard_singing】→ san:-5, hp:-5, flag:broke_the_song, goto ev_shore_night

### 16. ev_tide_trap（漲潮受困・危機）
art: 海水從石階兩側灌回，退路成孤島
zh: 潮回來得比任何潮汐表都快。石階兩側的海面接在一起，你站的位置成了縮小中的孤島。水面下，階梯的刻痕在發著微光排隊。
en: The flood comes in faster than any table allows. The sea joins hands on both sides of the stair, and your footing becomes a shrinking island. Below the surface, the carvings queue up, faintly glowing.
- a) 游回岸邊 / Swim for shore → hp:-8, goto ev_church
- b) 順著發光的刻痕走 / Follow the glowing carvings 【san_max:20 洞見】→ san:-6, goto ev_sea_cave
- c) 用鹽符逼退潮水 / Hold the flood with the salt charm 【requires item:salt_charm 消耗】→ remove_item:salt_charm, flag:salt_spent, goto ev_church

### 17. ev_mob（鎮民圍堵・危機）
art: 雜貨行門口圍成半圓的鎮民，笑容一致
zh: 他們在雜貨行門口圍成半圓，每一張臉都帶著同一個角度的微笑。「外地人，」老闆娘替所有人開口，「大潮之夜，早點休息。」
en: They form a half-circle outside the chandlery, every face wearing the same smile at the same angle. "Traveller," the chandler speaks for all of them, "big tide tonight. Best turn in early."
- a) 賠笑答應 / Smile and agree → san:-4, goto ev_inn
- b) 推開他們 / Shove through → hp:-7, flag:marked_by_town, goto ev_shore_night
- c) 微笑著站到他們的隊形裡 / Step into their formation, smiling 【san_max:15 洞見】→ flag:passed_as_one, goto ev_shore_night

## 第三幕：深淵祭

### 18. ev_shore_night（祭夜前岸・主幹）
art: 夜的海岸線，遠處海蝕洞口透出燈火與人影
zh: 大潮之夜。海退到你沒見過的遠處，像替什麼讓路。海蝕洞的方向有火光，和那首歌。你口袋裡的東西，決定你能走哪一條路進去。
en: The night of the great tide. The sea has withdrawn farther than you have ever seen it, as if making way. There is firelight in the mouth of the sea cave, and the song. What you carry decides which way in is yours.
- a) 走正面洞口 / The main mouth → hp:-6, goto ev_sea_cave
- b) 走日記畫的暗道 / The side way from the diary 【requires item:diary】→ goto ev_sea_cave
- c) 循女巫説的舊鹽道 / The old salt road the witch named 【requires flag:witch_truth】→ san:-4, goto ev_sea_cave
- d) 由帶路的「同伴」領進 / Let your escorts lead you in 【requires flag:passed_as_one】→ san:-6, goto ev_sea_cave

### 19. ev_sea_cave（海蝕洞・主幹）
art: 洞內火把成環，中央祭壇，人影跪伏如潮線
zh: 洞裡的火把排成環。跪伏的教眾像一條退不去的潮線。祭壇上，妹妹穿著白袍站著——沒有被綁。她看見你了，然後她移開了視線。
en: Torches ring the cave. The kneeling congregation lies like a tide that will not go out. On the altar your sister stands in white — unbound. She sees you. Then she looks away.
- a) 低頭混進跪伏的人群 / Kneel in among them → san:-5, goto ev_rite
- b) 沿洞壁陰影靠近祭壇 / Work the shadows toward the altar → hp:-4, goto ev_rite
- c) 直接喊她的名字 / Call her name across the cave → san:-3, hp:-5, flag:marked_by_town, goto ev_rite

### 20. ev_rite（深淵祭・主幹終局）【樣卡#23 定稿】
art: 祭司高舉一面鏡，祭壇上的白袍身影望入鏡中
zh: 祭司舉起的不是刀。是一面鏡子。妹妹看著鏡中的自己，表情是你從未見過的平靜。歌聲收攏成一個音，整個洞在等。
en: What the priest raises is not a knife. It is a mirror. Your sister regards herself in it with a calm you have never seen on her. The song narrows to a single note, and the cave holds its breath.
- a) 呼喊日記前半裡的小名 / Call the pet name from the diary 【requires item:diary】→ san:-5, flag:reached_her, goto ev_dawn_ferry
- b) 唸出日記後半的字句 / Speak the diary's second half 【requires flag:seen_truth】→ san:-15, flag:reached_her, flag:spoke_blasphemy, goto ev_dawn_ferry ※殘酷點：SAN 歸零即在此被拉入發狂線
- c) 看完儀式 / Watch the rite to its end 【san_max:10 洞見】→ san:-8, goto ev_mad_priest
- d) 衝上祭壇拉她 / Rush the altar → hp:-20, san:-5, flag:reached_her, goto ev_dawn_ferry

### 21. ev_dawn_ferry（晨霧渡輪・主幹收束）
art: 清晨碼頭，渡輪靠岸，霧比來時薄一線
zh: 天亮了，霧薄了一線。渡輪靠岸的汽笛像另一個世界的聲音。身後半步的位置，一路上沒有出過聲音——你沒有回頭確認過。
en: Morning, and the fog is one shade thinner. The ferry's horn sounds like another world's noise. The place half a step behind you makes no sound the whole way — and you never once turn to check.
- a) 帶她上船 / Take her aboard 【requires flag:reached_her】→ ending:ending_calm
- b) 只帶著日記上船 / Board with only the diary 【requires item:diary】→ san:-5, ending:ending_calm
- c) 回頭再看灰澳一眼 / One last look back at Grey Cove → san:-6, ending:ending_calm ※殘酷點候補

## 發狂線（SAN 歸零強制進入；亦可由 ev_rite.c 主動走入）

### 22. ev_madness_onset（發狂・入口）【固定 id，引擎強制轉入點】
art: 瞳孔裡的霧向內捲，街景在眼底重新對焦
zh: 霧不在街上了。霧在你眼睛裡面，往內捲。等它捲完，灰澳重新對焦——這一次，每樣東西都站在它真正的位置上。
en: The fog is no longer in the streets. It is inside your eyes, curling inward. When it settles, Grey Cove refocuses — and this time, everything stands where it truly stands.
- a) 睜著眼走回鎮上 / Walk back into town, eyes open → goto ev_mad_streets

### 23. ev_mad_streets（真視・灰澳）
art: 同一條街道的雙重曝光：人形與其真形重疊
zh: 鎮民還在對你微笑。現在你看得見微笑底下的臉，和臉底下的臉。奇怪的是——第三層那張，看起來最誠懇。
en: The townsfolk still smile at you. Now you can see the face beneath the smile, and the face beneath that. The strange part — the third one down looks the most sincere.
- a) 向第三層的臉回禮 / Return the third face's greeting → san:+3（轉錄注：發狂線內 SAN 僅具敘事意義，仍 clamp), flag:passed_as_one, goto ev_mad_priest
- b) 去碼頭看啟事牆 / Go read the notice wall → goto ev_mad_notices

### 24. ev_mad_priest（祭司真身・發狂線終局）
art: 祭司立於鏡前，鏡中無人，只有立起的深海
zh: 你終於看清祭司的鏡子照出什麼——不是任何人。是立起來的深海本身。祭司對你欠身，像對一位遲到多年的同僚。
en: At last you see what the priest's mirror holds — no one at all. It is the deep sea itself, stood upright. The priest bows to you, as to a colleague many years late.
- a) 還禮 / Bow in return → ending:ending_madness
- b) 站上祭壇的空位 / Take the empty place on the altar → hp:-999 ※轉錄注：觸發強制 death（殘酷條款範例）
- c) 替妹妹站上去 / Take it in her place 【requires flag:reached_her 不可能持有——發狂線註定空缺；轉錄注：此選項僅在極端路徑可見，作彩蛋】→ ending:ending_calm

### 25. ev_mad_notices（第八張啟事・發狂線收束）
art: 啟事牆前的背影正在貼上第八張，手中漿糊桶
zh: 啟事牆上多了第八張。照片裡的人你認得——你花了很久才想起是在哪裡見過。貼啟事的人轉過身，把漿糊桶遞給你。明天輪到你貼第九張。
en: There is an eighth notice on the wall now. You know the face in the photograph — it takes you a long while to place where you have seen it. The poster turns, and hands you the paste bucket. Tomorrow, the ninth is yours to hang.
- a) 接過漿糊桶 / Take the bucket → ending:ending_madness

## 結局（更新 P1 佔位文案）

- **ending_calm**（good）zh: 渡輪離岸時，霧沒有追出來。城市的早晨和你離開時一模一樣——而這竟是最可怕的部分。 en: The fog does not follow the ferry out. The city's morning is exactly as you left it — and that, somehow, is the worst part.
- **ending_death**（bad）zh: 人們在潮線以下發現了你。沒有人能解釋，為什麼你臉上的表情那麼像是鬆了一口氣。 en: They find you below the tideline. No one can explain why your face looks so very much relieved.
- **ending_madness**（bad）zh: 你留在灰澳。每天清晨去碼頭貼一張新的啟事。第八張的臉你越來越熟——只是再也想不起名字。 en: You stay in Grey Cove. Each dawn you hang a fresh notice at the pier. The face on the eighth grows more familiar every day — only the name will not come back.

## 轉錄注意事項（給實作工人）
1. `requires item:X 消耗` = requires{item:X} + effects{remove_item:X}；`requires flag` 照 schema。
2. ev_procession/ev_rite/ev_shore_night，以及 v1.1 接線後的 ev_streets/ev_church/ev_tidal_stairs，共 6 事件有 4 選項——schema 允許（brief 寫 2~3 為常態，4 為上限特例），若 validate 有 3 上限限制先回報。
3. 起點事件 = ev_dock（events.json 第一筆）。P1 佔位 5 事件全數替換，ev_madness_onset 保留 id 但文案全新。
4. 可達性守護要重跑並更新：三結局從預設開局可達、ending_calm 最短路徑會變長（預期 ≥6，實測定案 8）、洞見選項至少一處在窮舉內可見（v1.1 接線後實際共 10 處 san_max 選項，舊注「5 處」為 v1.0 估計）。
5. SAN 經濟總帳見骨架文件；主線回復點共三處：graveyard.c +5、room7.c +10、chandlery.b +2（船票小確幸，v1.1 更正——舊注「僅有兩處」過時）。ev_mad_streets.a +3 在發狂線內僅具敘事意義，不入總帳。
6. **v1.1 接線修訂（2026-08-06，孤兒事件歸圖）**：witch/barkeep/followed/procession/tide_trap/mob 六事件原無入口。新增入口三處（streets.d→barkeep、tidal_stairs.d→witch、church.d→procession【requires seen_truth，二幕收束點】）、改接三處（streets.b→followed、chandlery.c→mob、wreck.a→tide_trap，效果不變僅換 goto）。三幕入口自此可達：procession/mob/tide_trap 是通往 shore_night／sea_cave 的橋。
