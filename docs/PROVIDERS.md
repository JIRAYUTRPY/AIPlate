# รองรับหลาย AI platform

แอปแยกส่วน "อ่าน session" ออกเป็น **provider** ทุก provider ใช้ UI, การค้นหา, rename (ผ่าน alias), export และการเปิด terminal ร่วมกัน

## สถานะตอนนี้

| Provider | ข้อมูลอยู่ที่ | Resume | Fork | Rename | สถานะ |
|---|---|---|---|---|---|
| Claude Code | `~/.claude/projects/<project>/<id>.jsonl` (หรือ `$CLAUDE_CONFIG_DIR`) | `claude --resume <id>` | ✅ | เขียนลงไฟล์ | ใช้งานจริง |
| Codex CLI (GPT) | `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` (หรือ `$CODEX_HOME`) | `codex resume <id>` | – | alias ในแอป | ทดลอง: ทดสอบกับ fixture เท่านั้น |
| Gemini CLI | `~/.gemini/tmp/<sha256(path)>/chats/session-*.json` | `gemini --resume <id>` | – | alias ในแอป | ทดลอง: ทดสอบกับ fixture เท่านั้น |
| Local (Ollama, LM Studio, …) | – | – | – | – | อยู่ในแผน (ดูด้านล่าง) |

Provider จะแสดงอัตโนมัติเมื่อเจอโฟลเดอร์ข้อมูลของมัน ดูได้ที่ Settings → Sources

หมายเหตุ:
- Gemini เก็บแค่ hash ของ path โปรเจกต์ แอปจะจับคู่ hash กับ path ที่รู้จากเครื่องมืออื่น ถ้าจับคู่ไม่ได้ จะแสดงเป็น "(unknown project)"
- รูปแบบไฟล์ของ Codex และ Gemini เปลี่ยนตามเวอร์ชันได้ ถ้าเห็นข้อมูลไม่ครบ ให้เปิด issue พร้อมตัวอย่างไฟล์ (ลบข้อมูลลับออกก่อน)

## เพิ่ม provider ใหม่

1. เพิ่ม case ใน `ProviderID` (`Providers.swift`) พร้อมชื่อ, ไอคอน และสี
2. เขียน struct ที่ทำตาม `SessionProvider`:

```swift
struct MyProvider: SessionProvider {
    let id = ProviderID.mine
    var root: URL { … }                                // มีโฟลเดอร์นี้ = แสดงในแอป
    let newSessionCommand = "mytool"
    func sessionFiles() -> [SessionFile] { … }          // หาไฟล์ session ทั้งหมด (เร็ว ใช้แค่ stat)
    func summarize(_ f: SessionFile) -> SessionSummary { … }   // ชื่อ, cwd, จำนวนข้อความ, model
    func transcript(_ s: SessionSummary) -> [TranscriptItem] { … }
    func resumeCommand(_ s: SessionSummary, fork: Bool) -> String? { … }
}
```

3. เพิ่มลงใน `Providers.all`
4. ใส่ไฟล์ตัวอย่างใน `Tests/Fixtures/<provider>/` และเพิ่มการตรวจใน `scripts/smoke-test.sh` แล้ว CI จะทดสอบให้

ผลการ `summarize` ถูก cache ตาม mtime และขนาดไฟล์ จึงอ่านซ้ำเฉพาะไฟล์ที่เปลี่ยน แอป refresh ทุก 5 วินาที

## แผนต่อไป

1. **Local model (Ollama / LM Studio)**: เครื่องมือพวกนี้ไม่เก็บประวัติแชตเป็นไฟล์ จึงต้องทำเป็นหน้าแชตในแอปเอง
   - ต่อ API ที่เข้ากันได้กับ OpenAI (`http://localhost:11434/v1`, `http://localhost:1234/v1`)
   - เก็บประวัติเป็น JSONL ใน `~/Library/Application Support/Claude Sessions/chats/` แล้วอ่านผ่าน provider `local` แบบเดียวกับตัวอื่น
2. **GPT / Gemini ผ่าน API โดยตรง**: ใช้หน้าแชตเดียวกัน, เก็บ API key ใน Keychain และเลือก model ได้ในแต่ละ session
3. **% limit ของหลายแพลตฟอร์ม**: ขยาย `UsageMonitor` ให้รองรับหลายแหล่ง (เช่น rate-limit header ของ OpenAI)
4. **Continue across tools**: ส่งบทสนทนาจาก provider หนึ่งไปเป็น context ของอีก provider
