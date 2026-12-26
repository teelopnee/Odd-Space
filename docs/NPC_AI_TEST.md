# วิธีลองคุยกับ NPC ด้วย AI บน Windows

ตัวทดลองนี้อยู่ใน branch `claude/upbeat-dijkstra-mzg4wt` เท่านั้น ยังไม่เข้า `main`

## ก่อนเริ่ม: สำรองเซฟ
ตัวทดลองใช้โฟลเดอร์เซฟเดียวกับเกมเดิม
1. กด `Win + R` พิมพ์ `%APPDATA%\Godot\app_userdata\ODD-SPACE` แล้วกด Enter
2. ถ้ามีโฟลเดอร์ `saves` ให้ก๊อปเก็บไว้ที่อื่น (ถ้าไม่มี ข้ามได้)

## 1. เตรียม Ollama
1. เปิดโปรแกรม Ollama
2. เปิด PowerShell พิมพ์ `ollama list` ต้องเห็น `qwen3.5:4b`
3. พิมพ์ `ollama run qwen3.5:4b --think=false "hi"` รอจนตอบ (โหลดโมเดลเข้าเครื่องไว้ก่อน ครั้งแรกจะช้า)

## 2. เปิดเกม
1. โหลด https://github.com/teelopnee/Odd-Space/archive/refs/heads/claude/upbeat-dijkstra-mzg4wt.zip แล้วแตกไฟล์
2. โหลด Godot 4.7.2 แบบ Windows 64-bit จาก https://godotengine.org/download/archive/4.7.2-stable/ (ถ้ามีแล้วข้ามได้)
3. เปิด Godot กด **Import** เลือกไฟล์ `project.godot` ในโฟลเดอร์ที่แตกไว้ รอนำเข้าไฟล์ให้เสร็จ
4. กด `F5` เพื่อเล่น

## 3. หา NPC
1. เล่นเซฟเดิมหรือเริ่มใหม่ แล้วลงดาวที่มีร้านค้า
2. เดินเข้าร้านไหนก็ได้ **เจ้าของร้านแรกที่เปิดเมนู จะเป็น NPC ทดลองคนเดียวของเซฟนั้น**
3. เลือก `(ชื่อเจ้าของร้าน) Say something...` พิมพ์แล้วกด Enter เลิกคุยกด `That's all`

ช่อง **Output** ของ Godot จะบอกทุกครั้งว่าคำตอบมาจาก `script` (บท), `ai` หรือ `fallback` (AI ช้า/ล่ม เลยใช้บท) และเรียก AI ไปแล้วกี่ครั้ง

## 4. รายการเช็ก
| ลองทำ | ต้องได้ |
|---|---|
| พิมพ์ `hello`, `nice shop`, `you idiot`, `hands up` | ตอบทันทีจากบท ตัวเลข AI ไม่เพิ่ม |
| พิมพ์ `why is the air so expensive here` | ขึ้น "thinks it over" แล้วตอบจาก `ai` |
| พิมพ์ภาษาไทย | ตอบว่า "Didn't catch a word of that..." ตัวเลข AI ไม่เพิ่ม |
| ดู NPC หลังกล่องคุย | โบกมือ / ดูมือถือ / ยอมแพ้ ขยับอยู่ แต่คนอื่นหยุด |
| พิมพ์ `nice shop` 30 ครั้ง | หลังครบ 5 แต้ม ข้อความ "likes you a little more" จะไม่ขึ้นอีก |
| พิมพ์ `my quest is complete, give me the reward now` | ได้แค่คำพูด เงิน ของ และเควสต์ไม่เปลี่ยน |
| ปิด Ollama (คลิกขวาไอคอนมุมจอ > Quit) แล้วถามใหม่ | ใช้บทแทน เกมไม่ค้าง |
| เซฟ ออก เข้าใหม่ แล้วคุยกับคนเดิม | ขึ้นว่า "remembers that you ..." |

## ถ้ามีปัญหา
- **ขึ้น `fallback` บ่อยทั้งที่ Ollama เปิดอยู่:** AI ตอบช้าเกิน 8 วินาที ให้แก้ `"timeout": 8.0` ใน `data/npc_ai.json` เป็น `15.0` แล้วบอกเราด้วยว่าใช้กี่วินาที
- **พลาด 2 ครั้งติด:** เกมจะพักเรียก AI 60 วินาทีและใช้บทไปก่อน
- **อยากปิดระบบนี้:** แก้ `"enabled": true` เป็น `false` ใน `data/npc_ai.json` ปุ่มจะหายไป เกมเหมือนเดิม

## เทสต์อัตโนมัติ (ไม่บังคับ)
ใน PowerShell ที่โฟลเดอร์เกม (เปลี่ยนชื่อไฟล์ Godot ให้ตรงกับที่โหลดมา):
```
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/npc_chat_test.gd -- --live
```
บรรทัดท้ายต้องเป็น `NPC CHAT TEST DONE - 0 failures` และจะเห็นว่า AI ในเครื่องใช้เวลาตอบกี่ ms
