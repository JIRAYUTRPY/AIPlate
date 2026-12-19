# AIPlate

แอป macOS (SwiftUI) สำหรับดูและจัดการ session ของ AI coding CLI: **Claude Code** เป็นหลัก และอ่าน **Codex (GPT)** กับ **Gemini CLI** ได้ด้วย
คิดซะว่าเป็นหน้า GUI ของ `claude --resume`: ดูบทสนทนา, เปลี่ยนชื่อ, resume/fork ใน terminal ที่ใช้อยู่ และดู % limit ของแพลนได้จากแถบเมนูด้านบน

- 🗂 **ดู session ทุกโปรเจกต์** แยกตามโปรเจกต์และตามเครื่องมือ (Claude / Codex / Gemini) มีจุดเขียวบอก session ที่กำลังใช้อยู่
- 💬 **อ่านบทสนทนา** แสดงข้อความ, tool call (กดขยายดู input/output ได้), slash command และ thinking
- ✏️ **Rename**: ใช้รูปแบบเดียวกับ `/rename` ของ Claude Code ส่วนเครื่องมืออื่นจะเก็บชื่อไว้ในแอป
- ▶️ **Resume / Fork / เปิด session ใหม่** ได้ใน Terminal, iTerm หรือ Warp
- 🔍 **ค้นหา** ชื่อ, prompt, ID, branch หรือค้นในเนื้อหาบทสนทนาทั้งหมด
- 📊 **% limit ที่แถบเมนู** ทั้ง 5 ชั่วโมงและรายสัปดาห์ ขึ้นสีแดงและกะพริบเมื่อถึง 90%
- ⬆️ **อัปเดตอัตโนมัติ** จาก GitHub Releases มีตรวจ checksum ก่อนติดตั้ง
- 📤 Export บทสนทนาเป็น Markdown, ลบ session (ย้ายไปถังขยะ), เปิดลิงก์ PR และโฟลเดอร์ memory

## ติดตั้ง

<p align="center">
  <a href="https://github.com/JIRAYUTRPY/AIPlate/releases/latest/download/AIPlate-macOS.dmg">
    <img src="https://img.shields.io/badge/Download-DMG%20for%20macOS-8B5CF6?style=for-the-badge&logo=apple&logoColor=white" alt="Download DMG" height="44">
  </a>
  <br>
  <a href="https://github.com/JIRAYUTRPY/AIPlate/releases/latest"><img src="https://img.shields.io/github/v/release/JIRAYUTRPY/AIPlate?style=flat-square&color=8B5CF6" alt="Latest release"></a>
  <a href="https://github.com/JIRAYUTRPY/AIPlate/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/JIRAYUTRPY/AIPlate/ci.yml?style=flat-square&label=CI" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square&logo=apple" alt="macOS 14+">
</p>

เปิดไฟล์ DMG แล้วลาก **AIPlate** ไปไว้ที่ **Applications** ถ้าเปิดครั้งแรกไม่ได้ ให้คลิกขวาที่แอป → Open

หรือติดตั้งผ่าน terminal (โหลด, ตรวจ checksum และติดตั้งให้):

```sh
curl -fsSL https://raw.githubusercontent.com/JIRAYUTRPY/AIPlate/main/scripts/install.sh | sh
```

ต้องใช้ macOS 14 (Sonoma) ขึ้นไป รองรับทั้ง Apple Silicon และ Intel วิธีอื่นและการแก้ปัญหาดูใน [docs/INSTALL.md](docs/INSTALL.md)

## เอกสาร

| เรื่อง | ไฟล์ |
|---|---|
| ติดตั้ง, build เอง, ถอนการติดตั้ง | [docs/INSTALL.md](docs/INSTALL.md) |
| วิธีใช้, คีย์ลัด, limit ที่แถบเมนู | [docs/USAGE.md](docs/USAGE.md) |
| อัปเดตอัตโนมัติ, CI/CD, การออก release | [docs/UPDATES.md](docs/UPDATES.md) |
| รองรับหลาย AI (Claude / GPT / Gemini / local) | [docs/PROVIDERS.md](docs/PROVIDERS.md) |

## พัฒนา

```sh
swift build                    # build แบบ debug
./scripts/smoke-test.sh        # ทดสอบ parser ด้วย fixture ของทั้ง 3 provider
./build.sh --install           # build แอปแล้วติดตั้งไปที่ ~/Applications
```

โครงสร้างโค้ด (`Sources/AIPlate/`):

| ไฟล์ | หน้าที่ |
|---|---|
| `Providers.swift` | protocol `SessionProvider` และตัวอ่าน Claude / Codex / Gemini |
| `Parser.swift` | อ่าน JSONL ของ Claude Code (สแกนระดับ byte จึงเร็ว) |
| `Store.swift` | สถานะของแอป, cache, การค้นหา, rename/alias |
| `Views.swift`, `Theme.swift` | หน้าตาแอป (ธีม dark) |
| `Actions.swift` | สั่ง terminal (Terminal/iTerm/Warp), export, ลบ |
| `UsageMonitor.swift`, `LiveUsage.swift` | % limit ที่แถบเมนู |
| `Updater.swift` | ระบบอัปเดตตัวเอง |
| `LocalState.swift` | ใช้แทน `@State` เพื่อให้ build ได้ด้วย Command Line Tools อย่างเดียว ไม่ต้องลง Xcode |
