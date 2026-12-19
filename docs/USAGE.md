# วิธีใช้

## หน้าจอหลัก

```
┌ Sidebar ────────┬ Sessions ─────────────┬ บทสนทนา ─────────────────────┐
│ All sessions    │ ⌘K  ค้นหา…           │ [Claude] [project] ● live     │
│ SOURCES         │ ┌──────────────────┐ │ ชื่อ session ✎   Fork  ▶Resume │
│  Claude Code    │ │ ● ชื่อ session  2h │ │ folder · branch · model · $   │
│  Codex (GPT)    │ │ prompt ล่าสุด…   │ │                               │
│  Gemini CLI     │ └──────────────────┘ │   You ▸ …                     │
│ PROJECTS        │                      │ ✦ Claude ▸ …                  │
│  ■ MUAMAO   12  │                      │   ▸ Bash  ls -la              │
└─────────────────┴──────────────────────┴───────────────────────────────┘
```

- **SOURCES** กรองตามเครื่องมือ (จะเห็นเฉพาะเครื่องมือที่ติดตั้งไว้) กดซ้ำเพื่อยกเลิกการกรอง
- **PROJECTS** รวม session ของทุกเครื่องมือที่ใช้โฟลเดอร์เดียวกัน คลิกขวาที่โปรเจกต์เพื่อเปิด session ใหม่, เปิดโฟลเดอร์ หรือเปิดโฟลเดอร์ memory
- จุดเขียว ● หมายถึง session ที่มีการเขียนภายใน 2 นาทีล่าสุด ซึ่งน่าจะยังเปิดอยู่ใน CLI
- ไอคอน 📌 ข้างชื่อหมายถึง session ที่ถูกตั้งชื่อเองแล้ว

## คีย์ลัด

| คีย์ | ทำอะไร |
|---|---|
| ⌘K | ไปที่ช่องค้นหา (Esc ล้างคำค้น, ↓ ไปที่รายการ) |
| ↑ / ↓ | เลื่อนระหว่าง session |
| ⌘↩ | Resume ใน terminal |
| ⇧⌘K | Fork (Claude เท่านั้น) |
| ⌘E | Rename |
| ⌘⌫ | ย้ายไปถังขยะ |
| ⇧⌘C | Copy คำสั่ง resume |
| ⇧⌘N | เปิด Claude session ใหม่ในโปรเจกต์ที่เลือก |
| ⌘R | Refresh |
| ⌘, | Settings |

## Rename

- **Claude Code**: แอปเขียน `custom-title` ลงไฟล์ session แบบเดียวกับ `/rename` ชื่อจึงขึ้นใน `claude --resume` ด้วย
  ถ้า session นั้นยังเปิดอยู่ใน CLI ชื่ออาจถูกเขียนทับกลับ แอปจะเตือนไว้
- **Codex / Gemini**: เครื่องมือเหล่านี้ไม่มีชื่อ session ของตัวเอง แอปจึงเก็บชื่อ (alias) ไว้ในค่าตั้งค่าของแอปแทน

## Terminal

เลือกได้ที่ Settings → *Open sessions in*

| Terminal | วิธีที่แอปใช้ |
|---|---|
| Terminal.app | AppleScript `do script` |
| iTerm | AppleScript `create window` + `write text` |
| Warp | เขียน Launch Configuration ไว้ที่ `~/.warp/launch_configurations/claude-sessions.yaml` แล้วเปิด `warp://launch/…` |

ถ้าเปิด terminal ไม่ได้ แอปจะ copy คำสั่งไว้ใน clipboard ให้วางเอง

## % limit ที่แถบเมนู

แสดงเป็น `5h 42%  wk 18%`:
- ปกติเป็นสีปกติ, **≥ 75%** เป็นสีส้ม, **≥ 90%** เป็นสีแดงและกะพริบ
- คลิกเพื่อดูแถบความคืบหน้า, เวลาที่ limit จะ reset และแหล่งที่มาของข้อมูล

แหล่งข้อมูลมี 2 ทาง แอปจะใช้ค่าที่ใหม่กว่า:

1. **Live Usage from Anthropic** (คลิกเปิดในเมนู)
   อ่าน login ของ Claude Code จาก Keychain แล้วถามข้อมูลการใช้งานของแพลนจาก api.anthropic.com ทุก 1 นาที (เป็น endpoint เดียวกับที่ `/usage` ใช้)
   อัปเดตเองแม้ไม่ได้เปิด CLI แอปไม่แก้ไขและไม่ต่ออายุ token เอง ถ้า token หมดอายุ ให้เปิด Claude Code สักครั้งเพื่อต่ออายุ
2. **CLI status-line feed** (เมนู *Set Up CLI Status-Line Feed…*)
   ตั้ง `statusLine` ใน `~/.claude/settings.json` ให้ชี้ไปที่ `~/.claude/claude-sessions/statusline.sh`
   ทุกครั้งที่ CLI แสดง status line สคริปต์จะส่ง `rate_limits` มาให้แอป ไม่ต้องใช้ Keychain แต่ตัวเลขจะอัปเดตเฉพาะตอนที่ CLI เปิดอยู่

## Settings (⌘,)
- Updates: เปิด/ปิดการเช็กอัปเดตอัตโนมัติ, ดูเวอร์ชัน, Check Now
- Sources: ดูว่าเจอเครื่องมือไหนในเครื่องบ้าง
- General: เลือก terminal, แสดง thinking, ขยาย tool call โดยค่าเริ่มต้น
