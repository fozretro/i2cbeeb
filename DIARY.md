I2CBeeb Developer Diary
=======================

A reverse-chronological log of development status and milestones for the I2CBeeb ROM project. See the [README](README.md) for current usage, build, and feature documentation.

Status - Release v3.3 In Progress - Time & Config Sources Included from Upstream (12 Dec 2026)
----------------------------------------------------------------------------------------------

I worked with Barney Hilken, author of [Time & Config.](https://codeberg.org/Barneyntd/Time-Config.), on a pull request so the I2CBeeb build can include selected parts of his ROM source instead of keeping hardcoded copies. [Pull request 1](https://codeberg.org/Barneyntd/Time-Config./pulls/1) adds compile-time switches so his ROM stays byte-identical when those switches are left at his defaults, and the AP6 configure ROM keeps the behaviour it already ships. He has given his permission for this use. That permission is for this project. Nobody should infer that embedding his source is acceptable in any other case.

Until he merges that request, this branch pins the commit on `enable-code-embedding`. Once it is on his `main`, the pin moves to a commit there. That was the dependency I was waiting on. v3.3 can then start its journey toward being merged.

Applying the Slot 12 Fix at Dave Hitchens' (1 Dec 2026)
-------------------------------------------------------

I visited Dave Hitchens to apply the slot 12 fixes to my Plus 1 and AP6 boards. We got one done, and it works with Dave's reproduction Plus 1 and AP6. The original Acorn Plus 1 with an AP6 is not taking the fix. Dave is investigating that combination further.

Slot 12 ROM Failure — IC9, Not the ROM (Nov 2026)
-------------------------------------------------

I worked with Dave Hitchens to find out why the ROM fails in slot 12. The cause is the hardware and the programmable chip IC9, not the ROM image. A small bodge wire and an update to IC9 make it work.

In Dave's words:

The problem:
When writing to &FCD6 the nWR line is active before the data settles! This can, and obviously does, cause problems. If writing to RAM it isn’t really an issue as the needed data is there long enough to ensure it’s correct at the end of the write cycle. This issue is usually corrected by using PHI2 to ensure the data is stable when PHI2 becomes high.

Unfortunately PHI2 isn't available on the AP6, but, RD and WR is. As it happens both RD and WR, entering the AP6, are gated with PHI2 on the Plus 1. RD/PHI2 was already used in the address decoding but not WR/PHI2. The cure was adding WR/PHI2 to the (fortunate) spare pin in the PLD that decodes &FCxx.

OSWORD &0E (14) — Reconciling JGH's `RTCRead.bas` With Real Hardware (Jun 2026)
-------------------------------------------------------------------------------

I re-ran J.G.Harston's [`RTCRead.bas`](src/tests/native/RTCRead.bas) probe on real hardware and hit three failures — subcalls 2, 4 and 10 — even though my Vitest suite was green. Rather than invent a new test method, I treated the probe as ground truth and worked each failure back to its cause against JGH's [OSWORD &0E spec](https://beebwiki.mdfs.net/OSWORD_%260E). Two were genuine bugs; one was a documented standards clash.

### Subcalls 2 & 10 — convert a caller-supplied BCD block to a string

Two separate problems were hiding behind one symptom (a completely garbled string). First, the probe's own convert vector was internally inconsistent: its time half encoded a weekday of `&00` and an out-of-range hour, so it never matched the *"It's friday, it's five to five"* intent in the comment. I corrected the constant so it feeds a valid `Fri 03 Jul 2026 16:55:30`. Second — and this was a real ROM bug — my Compact formatter mishandled a weekday of `&00`, which JGH's spec explicitly allows as "unsupported". The day-name index computed `(weekday AND 7) − 1`, underflowed to `&FF`, and ran off the end of the day-name table, emitting a wrong-length day field that misaligned *every* subsequent field. I added a guard that renders a fixed-width three-space day for the unsupported case, so alignment is always preserved.

### Subcall 4 — a documented clashing subcode

This one wasn't a bug at all. JGH's spec lists subcall 4 twice: as the ANFS fileserver read, and as the I2C Control ROM's `"hh:mm:ss DDD dd-mm-yy tt"` temperature string — which is exactly what my ROM returned. But his generic probe decodes the standard Master layout `"DDD,dd mmm yyyy.hh:mm:ss"`, so it always reported my I²C string as malformed. Since the whole reason I'm doing this work is to align the ROM with Acorn's standards as JGH documents them, I changed `OSWORD 14,4` to return the standard Master string, sharing the existing type-0/8 formatter (types 0, 4 and 8 now converge on one routine). The `"hh:mm:ss DDD dd-mm-yy tt"` string is unchanged and still available through the `*NOW$`, `*NOW` and `*TEMP` commands.

### Result

All sixteen subcalls now behave correctly on hardware: strings for 0/4/8, BCD for 1/9, converts for 2/10, and a clean "No response" for 3/5/6/7 and 11–15. The lesson I keep relearning is that when a faithful probe disagrees with my unit tests, the unit tests are the thing to distrust: I'd been feeding them hand-picked clean data instead of the probe's literal vectors. The Vitest suite now replays the probe's exact buffers and mirrors hardware, and is green across every ROM variant.

UPURSFS `*CAT` Corruption on Electron+AP6 — A Workspace Overlap, Not a Timing Bug (Jun 2026)
-------------------------------------------------------------------------------------------

While hardware-testing my new `*CONFIGURE FILE` / Service 3 default-filing-system work, I hit a nasty symptom: with the **AP6 ROM (Plus 1 Support) loaded alongside UPURSFS** on my Acorn Electron, `*CAT` listings showed random `£` characters where spaces should be, and tokenised BASIC files failed to load with *"Bad program"*. `*UNPLUG`ging the AP6 ROM made it vanish. It only ever worked in MODE 6, and small files / `*COLD` loads usually escaped it — which initially smelled to me like a marginal cycle-timing problem in UPURS's bit-banged serial receive. **That hypothesis was wrong.** The real cause turned out to be a RAM **workspace overlap**, and it's a good reminder not to trust the first plausible story.

### Bisection

I ran a ROM-by-ROM bisection to rule out the obvious suspects: the corruption persisted with I²CBeeb, TUBEelk and AP6Count removed (classic AP6), and disappeared entirely when I swapped AP6 for a passive boot-counter ROM — so it wasn't mere ROM *presence*, it was **Plus 1 Support's code**. Narrowing further, Plus 1's serial IRQ turned out to be innocent; the trigger was its **ADC / 100 Hz poll** (`L8182`). So the culprit was the 100 Hz poll — but *why* a single, systematic **bit-6** error (`space &20` → `£ &60`)?

### Root cause: the UPURS receive buffer sits on top of Plus 1's workspace

UPURS receives into a buffer in the NMI/workspace page: `serbuf = $0D10`, filled `serbuf,X` for `X = 0 … bufsize (+overrun)`. Plus 1 Support keeps **its** workspace in the *same page* — `&0D68–&0D6C` (flags at `&0D68`, serial mask at `&0D6A`). The buffer index of `&0D68` is `$0D68 − $0D10 = $58 = 88`:

- **`bufsize = $60` (96):** the buffer's **tail (indices 88–95) lands directly on `&0D68–&0D6F`** — it overlaps Plus 1's live workspace.
- **`bufsize = $40` (64):** the buffer ends at `$0D50`, comfortably **below `&0D68`** — no overlap.

The damage happens in the **drain window, not the fill**. `getbytes` runs the whole burst under `SEI`, so the 100 Hz poll cannot fire mid-reception; the buffer is received intact. But `getbytes` then `CLI`s and `ReadData` copies the bytes out **with interrupts enabled** — and in that window the poll executes `ORA`/`STA &0D68` (its `&40` = printer-active / `&20` = ADC bits), overwriting the buffered bytes parked at `&0D68+` *before* they're read out. A space (`&20`) gets bit 6 (`&40`) forced on → `&60` = `£`. That single mechanism explains **every** observation I'd made: only with `$60` (overlap), gone with `$40` (no overlap), gone with the poll disabled (nothing writes `&0D68` during the drain), always bit 6 (the poll's flag bit), and data-dependent/intermittent (only the byte landing on `&0D68` at a tick is hit). It's a pre-existing UPURSFS-on-Electron-with-Plus-1 incompatibility that my `*CONFIGURE FILE` work merely *surfaced* by putting both ROMs together — not anything the new code caused.

### Why it had "always worked" before

My originally-installed UPURS ROM is built with `bufsize = $40`; the auto-select variant I first built for hardware testing used `$60`. The only difference between my installed FCB1 ROM and a fresh vendored build was likewise that single `bufsize` byte (`$40` vs `$60`, at file offset `0xC90`) — and I'd earlier dismissed it as harmless because the receive loop's `.T0…xskip` section is cycle-balanced to 15 cycles either way. It *is* timing-neutral; what it actually changes is **how far the buffer's tail reaches into the workspace page**. My `$40` build was simply never reaching `&0D68`.

### Two ways to fix it

1. **Plus 1 side — disable the 100 Hz ADC poll.** Pro: any `bufsize` works. Con: sacrifices ADC/joystick auto-conversion for everyone, and only stops *one* writer into the overlapped page rather than fixing the overlap.
2. **UPURSFS side — keep `bufsize = $40`** (or relocate `serbuf` off Plus 1's page) so the buffer never reaches `&0D68`. Pro: leaves Plus 1 Support fully functional, fixes the collision at source, and is the config my machine ran cleanly for years. Con: marginally smaller serial buffer (more CTS toggles, no timing impact). **This is my recommended real fix.**

I validated both on hardware. My final test build — the exact original UPURS ROM with **only** the `DEFAULT_FS` byte flipped (`0xAB: $04→$0E`) so it auto-selects on a plain Break, `bufsize` left at `$40` — runs with the **stock, unmodified AP6** and gives me both clean large-file transfers *and* working `*CONFIGURE FILE`. That build config is checked in as [`bin/upursfs/rom/src/upursfs-defaultfs-buf40.txt`](bin/upursfs/rom/src/upursfs-defaultfs-buf40.txt) (`DEFAULT_FS = TRUE`, `bufsize = $40`, `USER_PORT = &FCB1`).

OSWORD &0F (15) Write Path — Completing RTC Clock API Parity (Jun 2026)
-----------------------------------------------------------------------

With the OSWORD &0E (14) read subcalls all in place, the last substantive gap from JGH's [`RTCTest.bas`](src/tests/native/RTCTest.bas) probe was the **write** path, [OSWORD &0F (15)](https://beebwiki.mdfs.net/OSWORD_%260F). This is now implemented (`xosw15` in [`src/I2CBeeb.asm`](src/I2CBeeb.asm)), covering both the **BCD block** writes (subcall 3 = time, 4 = date, 7 = 7-byte time & date, 8 = 8-byte with century) and the **string** writes (8 = `"hh:mm:ss"`, 11 = `"dd mmm yyyy"`, 15 = `"DDD,dd mmm yyyy"`, 20 = `"dd mmm yyyy.hh:mm:ss"`, 24 = `"DDD,dd mmm yyyy.hh:mm:ss"`) — following JGH's convention that the subcall number is the data length and the component positions in `"DDD,dd mmm yyyy.hh:mm:ss"` are fixed. Subcall 8 is overloaded (8-byte BCD *or* `"hh:mm:ss"`), disambiguated on the byte at XY+3 (a BCD month is `<&20`; the string's `':'` is `&3A`). Centisecond (5) and timezone (9) writes are left out of scope, consistent with the read side.

The implementation reuses the existing `*TSET`/`*DSET` machinery: `getrtc` loads the current clock (preserving the Time-on-Break flag and any fields the subcall does not set), the caller's fields are overwritten, the buffer is range-checked, then `writetd` commits it. Out-of-range values (e.g. `RTCTest`'s deliberate `"34:34:45"`) leave the RTC unchanged while still claiming the call — exactly the "IGNORED" behaviour the probe expects. New parse helpers (`p2bcd`, `p4year`, `pmonth`, `pweekday`) reuse `asc_bcd` and the existing month/day name tables.

A key architectural point: **neither RTC chip stores the century** (the DS3231 write is seven bytes; the PCF8583 keeps only a 2-bit year plus a leap-year offset). So an explicit century supplied to the 4-/8-byte or 4-digit-year forms is *validated but not persisted* — reads re-derive it at the `&80` pivot, exactly as before. The practical consequence is that years **1980–2079 round-trip exactly**, which the tests now verify end-to-end (write via OSWORD 15, read back via OSWORD 14 type 1) rather than via the old `*TSET` stand-in. Full `./bin/build.sh` green: standalone 228/228, AP6 composite 45/45, classic 8/8; the write path cost 624 bytes, leaving ≈1221 free in the 16 KiB AP6 amalgam. With this — and with the Master read-string layout (`RTCRead.bas` PROCstring1) confirmed to match `OSW0E0`'s output exactly — OSWORD 14/15 RTC API parity with JGH's probes is complete.

OSWORD 14/15 Parity: Tracing JGH's RTC API Back to Its Sources (Jun 2026)
-------------------------------------------------------------------------

While closing the OSWORD 14/15 test gaps from JGH's shared `RTCRead.bas`/`RTCTest.bas` probes (issue #36), a puzzle emerged: the probes exercise subtypes — notably the **8-byte BCD block with explicit century** (read subcalls 8, 9, 10) — that simply do not appear in the canonical Acorn documentation. Our copy of *The New Advanced User Guide* (`refs/NewAdvancedUserGuide.pdf`, p.356) documents only OSWORD &0E (14) read subcalls **0, 1, 2** and a string format of `ddd,nn mmm yyyy.hh:mm:ss`. So where did the rest come from? This entry records the research and how it shaped the code and tests.

### What the research found

The "missing" subtypes are not undocumented Acorn behaviour — **JGH (J.G.Harston) is effectively the source.** He maintains the reference works that collate every known RTC implementation and then systematise them into a Y2K-safe API:

- [mdfs.net — RTC OSWORDs](https://mdfs.net/Docs/Comp/BBC/Osword/RTCOswords)
- [BeebWiki — OSWORD &0E (read)](https://beebwiki.mdfs.net/OSWORD_&0E)
- [BeebWiki — OSWORD &0F (write)](https://beebwiki.mdfs.net/OSWORD_%260F)

Key facts established:

1. **The AUG is accurate for 1986 hardware — it just predates the extensions.** BeebWiki notes *"The Master MOS 3 and MOS 4 implements subcalls 0,1,2. Unsupported subcodes are silently swallowed… Unpatched versions always consistently return the year in the date string as 19xx."* So stock Master MOS only ever did 0/1/2; the guide documents exactly that.

2. **The AUG even carries a known error here.** [adsb.co.uk — BBC Master 128 and Y2000](http://www.adsb.co.uk/bbc/bbc_master.html) documents a documentation bug in *both* the Master Series Reference Manual (p.D.3-25) and the New Advanced User Guide (**p.356** — the page we read) regarding the OSWORD &0F write parameter block, plus the underlying Y2K faults: the read code hardwires "19" as the century, and the write code ignores the user-supplied century. This Y2K problem is what motivated the extended API.

3. **JGH's unifying rule: "+8 selects the 8-byte (with-century) block."** Adding 8 to a subcall switches the 7-byte (no-century) variant to the 8-byte (with-century) variant, giving clean pairs:

   | 7-byte | 8-byte | Operation                |
   |:------:|:------:|--------------------------|
   |   0    |   8    | Read as string           |
   |   1    |   9    | Read as BCD              |
   |   2    |   10   | Convert BCD → string     |

   He filled the gaps by collating the real-world subsets each implementation provided: **Master ANFS 4.2x** (0,1,3,4), **RISC OS** (0,1,2,3), **BBC ANFS 4.0x/4.1x** (only 4).

4. **I2CBeeb is itself cited in the reference.** BeebWiki documents read subcall 4 as: *"`XY?0=4` Return `"hh:mm:ss DDD dd-mm-yy tt"`,CR where tt is temperature. **(I2C Control ROM)**"* — i.e. JGH wrote *our* `*NOW$` / type-4 behaviour into his reference page. The relationship is genuinely two-way.

5. **Century-pivot divergence (a real parity decision).** Two conventions exist:
   - **JGH/MDFS + the Master Y2K patch:** years 1980–2079 (`year >= &80` ⇒ 19xx, else 20xx) — the `&80` pivot.
   - **RISC OS Open** ([OS_Word 14,1 BCD Format](https://www.riscosopen.org/wiki/documentation/show/OS_Word%2014_1%20BCD%20Format)): 0–65 ⇒ 2000–2065, 66–99 ⇒ 1966–1999 (and explicitly deprecates the 2-digit-year call as non-Y2K-compliant).

### How it drove the code and tests

This research turned the probe matrix from a black box into an intentional design, and directly shaped what we built:

- **Implemented type 10** (convert 8-byte BCD → Compact string) to pair with the existing type 2, following JGH's "+8" rule. The 8-byte handler reads an explicit century byte and reuses the existing `OSW0E0fmt` formatter.
- **Unified century handling** in `OSW0E0fmt`: the formatter now prints a BCD century from `buf07`, and a new `osw_infercc` helper derives it for the no-century callers (types 0 and 2). We deliberately used the **`&80` pivot (1980–2079)** to match JGH's probe matrix rather than the RISC OS split.
- **Pinned the test expectations to the source.** The vitest cases in `src/tests/vitest/standalone/osword14.test.ts` assert the exact Compact strings JGH's probes expect (e.g. type 10 with explicit century `&19` → `"Fri,03 Jul 1926.16:55:30"`), and the reconciliation table in [`refs/JGH-native-probes-vitest.md`](refs/JGH-native-probes-vitest.md) maps every probe subtype to its vitest coverage so remaining gaps stay visible.

### What it tells us about the next step (OSWORD 15 write)

The same sources resolve the string-vs-BCD question that was blocking the write path: JGH's OSWORD 15 (&0F) supports **both** — BCD writes (`3`=3-byte, `4`=4-byte, `7`=7-byte, `8`=8-byte-with-century) **and** string writes (`8`="hh:mm:ss", `15`="DDD,dd mmm yyyy", `24`="DDD,dd mmm yyyy.hh:mm:ss"). Note `8` is overloaded (8-byte BCD *or* the "hh:mm:ss" string), disambiguated by content/length. For reference, RISC OS implements `5,8,15,24` and Master MOS only `8,15,24`. `RTCTest.bas` exercises the **BCD** write forms, so that is the parity target for our write path.

Status - Release v3.3 In Progress - Configure Refinements and ROM Unit Testing (May/Jun 2026)
--------------------------------------------------------------------------------------------

This work builds on the Jan 2026 configure integration with a number of refinements. **Factory reset** (hold **`R`** on break) and **automatic init** of new or blank NVRAM are now supported, with the NVRAM layout and init marker documented in the [README](README.md). `*LANG` and `*TUBE` are treated as session/local-only and do not write to NVRAM. Time & Config sources are now copied in-tree under [`src/configure/`](src/configure/) (rather than extracted at build time), with AP6-specific edits applied directly. Automated ROM unit tests run during `./bin/build.sh`, complementing the on-machine `*I2CTEST` checks. BBC-family scope and the I²C RTC addresses are also documented in more detail in the README.

Status - Release v3.3 In Progress - Test Framework and Configure Support (Jan 2026)
----------------------------------------------------------------------------------

This release introduces significant enhancements including integration with the Time & Config ROM for configuration management and ROM control features. The `*CONFIGURE` and `*STATUS` commands enable system configuration settings to be stored in NVRAM and applied on boot, while `*INSERT` and `*UNPLUG` commands provide ROM management capabilities. These features are currently available only in Electron AP6 builds due to NVRAM requirements—the PCF8583 RTC chip provides sufficient free RAM for configuration storage, while the DS3231 RTC chip used in BBC Micro and basic Electron builds has no user-accessible RAM. The build system has been updated to disable configure features for BBC and Electron builds, keeping them enabled only for Electron AP6 builds. Additionally, the `*I2CTEST` command has been implemented to provide comprehensive automated testing of I2C functionality across all target platforms. For more information on the test framework, see the Test Framework *I2CTEST section in the [README](README.md).

Status - BeebAsm Migration Complete (Sep 2025)
----------------------------------------------

The main source code has been successfully migrated from Lancs Assembler to BeebAsm and is now located in `/src` (original Lancs Source code is for now in `/src.lancs` but will of course not be updated going forward). This migration represents a significant improvement to the development workflow, eliminating the need to run B-em emulator to compile with the Lancs Assembler. The development process is now much faster with native compilation on modern systems, and provides full compatibility with modern editors such as Visual Studio Code and its 6502 tooling extensions.

The migration required careful attention to assembler syntax differences, particularly converting high/low byte operators from Lancs `>/<` syntax to BeebAsm `HI()/LO()` functions, and fixing endianness issues by converting `DFDB` (big-endian) to `EQUB HI(), LO()` format. The result is byte-for-byte compatibility with the original Lancs Assembler ROMs, verified through comprehensive binary comparison testing using both manual `cmp` commands and custom Python comparison tools.

Status - v3.2 Release
---------------------

This adds support for type 0 OSWORD 14 handling to ensure `*TIME` and `PRINT $TIME` on the BBC Master Compact work - when using the I2CB ROM. This is based on the patch shared [here](https://www.stardot.org.uk/forums/viewtopic.php?p=371328#p371328). I have not tested as yet on the Electron or Electon AP6 targets, but plan to, in theory they have not changed since v3.1 behavior as this was a purely additional change... An ssd and each rom in is under `\dist`. Also of note is that `TIME="bla..."` is not supported yet - more fun later (remind to check `\src.softrc`)

Status - AP6 Target Beta
------------------------

Current status is this variant of the **I2CBeeb ROM by MartinB** is working with a reasonble level of testing with an AP6. However it is currently labelled as **Beta**, so please expect some bugs and report on the thread. It can be downloaded from here `/dist/i2c/I2C32EAP6.rom`. See known issues below. 

SMJoin Compatibility Implementation (Sept 2025)
------------------------------------------------

**I2C ROM Successfully Integrated into Combined AP6 ROM System ✅**

Successfully implemented SMJoin compatibility for the I2C ROM, enabling it to be combined with other AP6 ROMs into a single 16KB ROM image. For detailed technical information about the ROM relocation and chaining mechanisms, see [smjoin.md](/bin/buildap6/smjoin.md).

**Key Achievements:**
- **5 ROMs successfully combined**: AP1v131, AP6v134, TUBEelk, AP6Count, I2C
- **Total size**: 12.8KB (well under 16KB limit with 3.5KB free space)
- **SMJoin compatibility**: Proper relocation data generation and ROM header format
- **Automated build and test pipeline**: Complete workflow from I2C compilation to ROM testing

**Technical Implementation:**
- **Dual compilation process**: Compile ROM at $8000 and $8100 to generate relocation data
- **Node.js relocation tool**: `smjoin-reloc.js` compares builds and generates compressed relocation bitmap
- **Header modification simulation**: Sets header bytes first, then generates bitmap accounting for new candidate bytes
- **Service entry adjustment**: Automatically adjusts addresses for relocation from $8000 to $8100

**Build Tools:**
- `bin/buildap6.sh` - Unified build pipeline script with testing flags
- `bin/buildap6/smjoin-build-i2c-rom.sh` - Builds I2C ROM at both $8000 and $8100
- `bin/buildap6/smjoin-reloc.js` - Node.js tool for relocation data generation
- `bin/buildap6/smjoin-create.js` - Node.js port of BBC BASIC SMJoin tool
- `bin/buildap6/smjoin-test.js` - Playwright-based ROM testing with emulator automation
- `dist/ap6.rom` - Final combined ROM output

**Documentation:**
- `SMJOIN.md` - Comprehensive documentation of ROM relocation and chaining mechanisms
- Detailed explanation of candidate bytes, relocation bitmap generation, and header modification
- Step-by-step instructions for both BBC BASIC and non-BBC BASIC ROMs
- Complete example of relocation bitmap generation process

**Validation:**
- All 5 ROM tests pass: AP6.rom, LatestAP6.rom, I2C.rom, LatestI2C8000.rom
- I2C ROM correctly relocates service address and integrates with AP6 Plus
- Relocation data generation is stable and reproducible
- ROM header format matches SMJoin requirements
- Emulator testing confirms "RH Plus 1" display in combined ROM

**Result:** The I2C ROM is now fully compatible with the SMJoin system and can be combined with other AP6 ROMs into a single 16KB ROM image, providing a complete AP6 ROM solution with automated testing.

TreeROM Version Compatibility Issue (Sep 2025)
-----------------------------------------------

**Issue Identified: TreeROM Version Mismatch Preventing Full ROM Combination**

During testing of the complete AP6 ROM combination (including TreeROM), a version compatibility issue was discovered that prevents the full 5-ROM combination from fitting within the 16KB limit.

**Problem Analysis:**
- **Current TreeROM available**: Version 1.62 (8,704 bytes) - too large for 16KB ROM
- **Original AP6v134t.rom used**: TreeCopy Version 1.61 (8,291 bytes) - fits successfully
- **Available space**: 8,448 bytes (after combining AP1v131, AP6v134, TUBEelk, AP6Count, I2C)
- **Space deficit**: 256 bytes (8,704 - 8,448 = 256 bytes)

**Critical Discovery:**
The original AP6v133t.rom (16,067 bytes) contained **5 ROMs without I2C**:
- AP1v131, AP6v133, TUBEelk, AP6Count, TreeROM
- **No I2C ROM was included in the original combination**

Our current build includes **4 ROMs plus I2C** (12,887 bytes), which leaves 8,448 bytes available for additional ROMs.

**Detailed Size Analysis:**
- **TreeCopy 1.61** (original): 8,291 bytes ✅
- **TreeROM v1.62** (available): 8,704 bytes ❌ (256 bytes too large)
- **Available space**: 8,448 bytes
- **Size difference**: TreeROM v1.62 is 413 bytes larger than TreeCopy 1.61
- **Conclusion**: The 16KB ROM space can accommodate either the original 5 ROMs OR 4 ROMs + I2C, but not all 6 ROMs together

**Root Cause:**
The source code analysis at [MDFS TreeCopier](https://mdfs.net/Software/CommandSrc/FileUtils/TreeCopier/) confirms that TreeCopy version 1.62 source is larger than version 1.61, explaining the size difference. The original AP6v133t.rom was built using the smaller TreeROM version 1.61.

**Current Status:**
- ✅ **4-ROM combination works perfectly**: AP1v131, AP6v134, TUBEelk, AP6Count, I2C (12,887 bytes)
- ❌ **5-ROM combination fails**: Adding TreeROM 1.62 exceeds 16KB limit by 256 bytes
- ✅ **All tests pass**: Complete build and test pipeline functional without TreeROM
- ✅ **Binary analysis confirmed**: AP6v134t.rom contains TreeCopy 1.61 (8,291 bytes), not 1.62

**Reference:** [MDFS TreeCopier Source](https://mdfs.net/Software/CommandSrc/FileUtils/TreeCopier/) - Contains source code for both TreeCopy 1.61 and 1.62 versions.

Merging I2C ROM into the AP6 Main ROM Update (Jan 2025)
-------------------------------------------------------

I have been reviewing the orignal build scripts to merge 4 ROMs into 1 and have got them running via b-em emulator and its co-processor emmulation (previously looks like the scripts ran on an A5000). The src.AP* folders contain files I have been downloading to get to the point where I can reproduce the current merged ROM from the existing ROM images. This will prove I have the build tools/scripts working. There is however a difference I am exploring with Dave Hitchens at present. Once this is resolved I can apply the realloc table to the I2C ROM and merge it in as well (its about 4kb and we have 8kb spare!). Oh and I also spent a chunk of time getting b-em building on my Macbook running Silcon hardware - build in in /bin/b-em.

Leap Year and PCF8583 Year Handling (Jul 2024)
----------------------------------------------

Added logic to handle the PCF8583's limited year storage, which only keeps a 2-bit year (a four-year span). Shadow year and offset values are persisted alongside it and reconciled each time the date/time is read so the full year can be recovered, including across leap-year boundaries and after long periods without power-on. Because this is hard to exercise by waiting for real time to pass, the poke-based test procedures below emulate the relevant conditions (last-year sync with `*TBRK` on and off, and leap-year overflow).

**Note:** These tests actually require the validation logic *I2CTXB commenting out (the `JSR txbval` and `BCS txbpx` in `txbparse`) as the I2CRXB normally does not allow the reserved storage to be written.

**Test 1** - Last year sync properly with the current year (*TBRK off)

    Step 1
    *DSET Mon 01-01-20
    *NOW
    Assert &A10=32 (offset)
    Assert &A11=0  (last year and boot toggle)

    Step 2
    *DSET Mon 01-01-22
    *NOW
    Assert &A10=32  (offset)
    Assert &A11=128 (last year and boot toggle)

    Step 3 - This emulates the machine not having been powered up since 2020
    A%=0
    *I2CTXB 50 #11 A%
    A%=42
    *I2CRXB 50 #11 A%
    Assert A%=0

    Step 4
    *NOW
    Assert: Year is still 22
    Assert: &A11=128

    Step 5
    A%=42
    *I2CRXB 50 #11 A%
    Assert A%=128

**Test 2** - Last year sync properly with the current year (*TBRK on)

    Step 1
    *DSET Mon 01-01-20
    *NOW
    Assert &A10=32 (offset)
    Assert &A11=1  (last year and boot toggle)

    Step 2
    *DSET Mon 01-01-22
    *NOW
    Assert &A10=32  (offset)
    Assert &A11=129 (last year and boot toggle)

    Step 3 - This emulates the machine not having been powered up since 2020
    A%=1
    *I2CTXB 50 #11 A%
    A%=42
    *I2CRXB 50 #11 A%
    Assert A%=1

    Step 4
    *NOW
    Assert: Year is still 22
    Assert: &A11=129

    Step 5
    A%=42
    *I2CRXB 50 #11 A%
    Assert A%=129

**Test 3** - Check it adjusts for wrap around of year in RTC (*TBRK off)

    Step 1
    *DSET Mon 01-01-22
    *NOW
    Assert &A10=32  (offset)
    Assert &A11=128 (last year and boot toggle)

    Step 2
    *DSET Mon 01-01-25
    *NOW
    Assert &A10=36  (offset)
    Assert &A11=64  (last year and boot toggle)

    Step 3 - This emulates the machine not having been powered up since 2022
    A%=32
    *I2CTXB 50 #10 A%
    A%=42
    *I2CRXB 50 #10 A%
    Assert A%=10
    A%=128
    *I2CTXB 50 #11 A%
    A%=42
    *I2CRXB 50 #11 A%
    Assert A%=128

    Step 4
    *NOW
    Assert year is 25
    Assert &A10=36
    Assert &A11=64
