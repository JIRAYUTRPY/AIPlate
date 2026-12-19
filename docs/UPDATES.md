# อัปเดตอัตโนมัติและ CI/CD

## แอปอัปเดตตัวเองอย่างไร

```
GitHub Releases (latest)
  ├─ AIPlate-macOS.zip
  └─ AIPlate-macOS.zip.sha256
        │  1. เช็กตอนเปิดแอป (หลังผ่านไป 8 วินาที) และทุก 6 ชั่วโมง
        ▼     GET api.github.com/repos/<UpdateRepository>/releases/latest
   ถ้าเวอร์ชันใหม่กว่า → ถามผู้ใช้: Install & Relaunch / Later / Skip This Version
        │  2. โหลด zip แล้วตรวจ SHA-256 ถ้าไม่ตรง หรือไม่มีไฟล์ checksum จะไม่ติดตั้ง
        │  3. แตกไฟล์ด้วย ditto แล้วเช็กว่า CFBundleIdentifier ตรงกับแอปเดิม
        │  4. สคริปต์ช่วยรอให้แอปปิดก่อน แล้วสลับ bundle
        │     ถ้าสลับไม่สำเร็จจะคืนของเดิม จากนั้นลบ quarantine และเปิดแอปใหม่
        ▼
   แอปเวอร์ชันใหม่
```

- repo ที่ใช้เช็กอัปเดตถูกฝังไว้ใน `Info.plist` (key `UpdateRepository`) ตอน build
  CI ใส่ `${{ github.repository }}` ให้อัตโนมัติ ถ้า build เองบนเครื่อง ค่าเริ่มต้นคือ `JIRAYUTRPY/AIPlate` (เปลี่ยนได้ด้วย `UPDATE_REPO=…`)
- **repo ต้องเป็น public** เพราะ updater เรียก GitHub API แบบไม่ login
- ปิดการเช็กอัตโนมัติได้ที่ Settings → Updates ส่วนการเช็กเองทำได้จากเมนูแอป → *Check for Updates…* หรือจากไอคอนที่แถบเมนู
- ถ้าแอปอยู่ในโฟลเดอร์ที่เขียนไม่ได้ (เช่น `/Applications` ที่ต้องใช้สิทธิ์ admin) แอปจะเสนอให้เปิดหน้า release เพื่ออัปเดตเองแทน

## Workflows

### `.github/workflows/ci.yml`: ทุก push ไปที่ main และทุก PR
1. `swift build`
2. `scripts/smoke-test.sh` ทดสอบ parser ของ Claude, Codex และ Gemini ด้วยไฟล์ใน `Tests/Fixtures`
3. build แอปแบบ universal และ zip
4. เช็กว่า binary มีทั้ง arm64 และ x86_64
5. อัปโหลด zip เป็น artifact เก็บไว้ 14 วัน

### `.github/workflows/release.yml`: เมื่อ push tag `v*`
1. ดึงเวอร์ชันจาก tag (`v1.2.0` → `1.2.0`)
2. build และรัน smoke test
3. sign และ notarize ถ้ามี secret
4. `UNIVERSAL=1 ./build.sh --zip`
5. สร้าง GitHub Release พร้อม release notes อัตโนมัติ และแนบไฟล์:
   - `AIPlate-macOS.dmg` (+ `.sha256`): สำหรับคนโหลดไปติดตั้ง ปุ่ม Download DMG ใน README ลิงก์มาที่ไฟล์นี้ของ release ล่าสุด
   - `AIPlate-macOS.zip` (+ `.sha256`): ไฟล์ที่ updater ในแอปใช้

ถ้าต้อง build tag เดิมใหม่ ให้ใช้ *Run workflow* แล้วใส่ชื่อ tag

## ออกเวอร์ชันใหม่

```sh
scripts/release.sh 1.1.0
```

สคริปต์จะแก้ไฟล์ `VERSION`, commit, สร้าง tag `v1.1.0` แล้ว push จากนั้น Actions จะ build และเผยแพร่ให้
ผู้ใช้ที่เปิดแอปอยู่จะได้รับแจ้งเตือนอัปเดตภายใน 6 ชั่วโมง

## Sign และ Notarize (ไม่บังคับ)

ถ้าไม่ตั้งค่า แอปจะเป็น ad-hoc signed: การอัปเดตอัตโนมัติยังทำงานได้ แต่การติดตั้งครั้งแรกต้องคลิกขวา → Open
ถ้ามีบัญชี Apple Developer ให้ใส่ secret เหล่านี้ใน repo:

| Secret | ค่า |
|---|---|
| `MACOS_CERT_P12` | ใบรับรอง *Developer ID Application* (.p12) ที่ encode เป็น base64 |
| `MACOS_CERT_PASSWORD` | รหัสผ่านของไฟล์ .p12 |
| `MACOS_SIGN_IDENTITY` | เช่น `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | Apple ID ที่ใช้ notarize |
| `APPLE_TEAM_ID` | Team ID |
| `APPLE_APP_PASSWORD` | app-specific password จาก appleid.apple.com |
