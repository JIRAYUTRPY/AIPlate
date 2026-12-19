# การติดตั้ง

## ความต้องการ
- macOS 14 Sonoma ขึ้นไป (Apple Silicon หรือ Intel)
- มี Claude Code, Codex CLI หรือ Gemini CLI อย่างน้อยหนึ่งตัวที่เคยใช้งานแล้ว แอปจะอ่าน `~/.claude`, `~/.codex` และ `~/.gemini`

## วิธีที่ 1: DMG (ง่ายที่สุด)

1. โหลด [AIPlate-macOS.dmg](https://github.com/JIRAYUTRPY/AIPlate/releases/latest/download/AIPlate-macOS.dmg) จากปุ่ม **Download DMG** ในหน้า README
2. เปิดไฟล์ DMG แล้วลาก **AIPlate** ไปไว้ที่ **Applications**
3. เปิดครั้งแรกด้วยการ **คลิกขวา → Open** (ไม่ต้องทำถ้า build ถูก notarize แล้ว)

ถ้าลงไว้ใน `/Applications` และบัญชีของคุณไม่มีสิทธิ์เขียนโฟลเดอร์นั้น การอัปเดตอัตโนมัติจะพาไปหน้า release ให้โหลดเองแทน
ถ้าอยากให้อัปเดตเองได้เสมอ ให้ลงไว้ที่ `~/Applications`

## วิธีที่ 1b: สคริปต์ติดตั้ง

```sh
curl -fsSL https://raw.githubusercontent.com/JIRAYUTRPY/AIPlate/main/scripts/install.sh | sh
```

สคริปต์จะทำตามนี้:
1. โหลด release ล่าสุด (`AIPlate-macOS.zip`) กับไฟล์ `.sha256`
2. ตรวจ checksum ถ้าไม่ตรงจะหยุดทันที
3. ติดตั้งไปที่ `~/Applications/AIPlate.app` (เปลี่ยนที่ได้ด้วย `DEST=/Applications`)
4. ลบ quarantine flag แล้วเปิดแอป

ถ้า fork repo ไปใช้เอง ให้ใส่ `REPO=owner/repo` ไว้หน้าคำสั่ง

## วิธีที่ 2: โหลด zip จาก GitHub Releases

1. ไปที่หน้า **Releases** แล้วโหลด `AIPlate-macOS.zip`
2. แตกไฟล์ แล้วลาก `AIPlate.app` ไปไว้ที่ `~/Applications`
3. เปิดครั้งแรกด้วยการ **คลิกขวา → Open** เพราะ build ที่ไม่ได้ sign ด้วย Developer ID จะถูก Gatekeeper บล็อก หรือรัน:
   ```sh
   xattr -dr com.apple.quarantine ~/Applications/"AIPlate.app"
   ```

> ถ้าตั้ง secret สำหรับ sign และ notarize ไว้ใน CI (ดู [UPDATES.md](UPDATES.md)) ไม่ต้องทำข้อ 3

## วิธีที่ 3: build เอง

ไม่ต้องมี Xcode เต็ม ใช้ Command Line Tools อย่างเดียวได้ (`xcode-select --install`)

```sh
git clone https://github.com/JIRAYUTRPY/AIPlate.git
cd aiplate
./build.sh --install          # build แล้วติดตั้งไปที่ ~/Applications
UNIVERSAL=1 ./build.sh --zip  # ทำไฟล์ zip แบบ release (arm64 + x86_64)
```

## สิทธิ์ที่แอปจะขอ

| ตอนไหน | สิทธิ์ | ใช้ทำอะไร |
|---|---|---|
| กด Resume ครั้งแรก | Automation → Terminal / iTerm | สั่งเปิดหน้าต่างและรันคำสั่ง (Warp ไม่ต้องใช้สิทธิ์นี้) |
| เปิด *Live Usage* | Keychain: "Claude Code-credentials" | อ่าน login ของ Claude Code เพื่อดึง % limit (เลือก Always Allow จะได้ไม่ถามซ้ำ) |

ถ้าเคยกดปฏิเสธไปแล้ว แก้ได้ที่ System Settings → Privacy & Security → Automation

## ถอนการติดตั้ง

```sh
rm -rf ~/Applications/"AIPlate.app"
defaults delete local.aiplate          # ค่าตั้งค่าและชื่อ alias ที่เก็บไว้ในแอป
rm -rf ~/.claude/aiplate               # สคริปต์ status line และไฟล์ usage
```

ถ้าเคยเปิด CLI status-line feed ไว้ ให้ลบ key `statusLine` ออกจาก `~/.claude/settings.json` ด้วย
ไฟล์ session ของ Claude, Codex และ Gemini จะไม่ถูกแตะ
