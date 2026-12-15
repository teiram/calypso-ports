
module KEYBOARD(
  input CLKSYS,
  input RESETBn,
  input  [10:0] ps2_key,
  input [7:0] MDATA_in,
  output [7:0] SKDATA,
  output [7:0] MKDATA,
  input KDATAn,
  input KACKNGn,
  input RFD00n,
  input RFD01n,
  input EB,
  input SEB,
  input SCLK2,
  input WFD02n,
  output KSTROBEn,
  output BREAKn,
  input fm8_switch,
  output LPMASKn,
  output TMMASK,
  output KEYINn,
  // FM77AV encoder commands $04 (repeat on/off) and $05 (repeat timing),
  // decoded in AVKEYBOARD.v. Idle on the FM-7.
  input RPT_MODE_STB,
  input RPT_MODE_ON,
  input RPT_TIME_STB,
  input [7:0] RPT_DELAY,
  input [7:0] RPT_INTERVAL,
  // FM77AV encoder $00 picks the key code system: 0 FM-7, 1 FM16beta, 2 scan.
  // Always 0 on an FM-7, whose encoder does not exist.
  input [1:0] KEY_CODING,
  // FM77AV encoder $02 set LED (00 CAP on, 01 CAP off, 02 KANA on, 03 KANA off)
  // and $03 get LED (b0 CAP, b1 KANA), decoded in AVKEYBOARD.v. The lamps ARE
  // the lock states, so the command sets the mode, not just a light.
  input       LED_STB,
  input [1:0] LED_VAL,
  output      CAPS,
  output      KANA
);

reg press_btn;
reg [8:0] code;
// $FD01 / $D401: the last key code, $FF from power-on until the first key.
//
// $FF, not $00. 77AVEMU initialises lastKeyCode to 0xFF and says why, in four
// places: "Death Force Expects non-zero read from $FD01 on reset"
// (fm77avkeyboard.h:66, fm77avkeyboard.cpp:218,754,796). Shounen Mike is the
// same class: its main-CPU $FDxx stream runs in lockstep with the reference for
// 20593 accesses, and the FIRST disagreement is `LDA $FD01` at pc=$610B on
// frame 10, where the reference reads $FF and this returned $00.
//
// And it HOLDS the last code after the key is released. The FM-7 keyboard sends
// nothing on a release, and both references leave the register alone then: CSP
// changes keycode_7 only when a code is delivered (keyboard.cpp:569), 77AVEMU
// sets lastKeyCode only on a press (fm77avkeyboard.cpp:365,445). This core used
// to reset it on every release -- to $00, later to $FF (794d016, whose evidence
// was only ever about the power-on read above). Dig Dug depends on the hold: it
// steers by polling $FD01 at pc=$6D9F about every 12 frames. On 77AVEMU, a
// RETURN released 600 frames earlier still reads $0D there on every poll, and
// after a 6-frame tap on keypad 4 every poll reads $34. Here, with the reset,
// the one poll that fell inside that 6-frame press read $34 and the next 195
// read $FF, and Dig Dug never left the centre of the screen (Game 012.d77,
// 34 x $0D / 69 x $34 once the reset was removed).
//
// FM-Techknow says the same of the real machine (5-1-5, p.118): unlike the key
// input buffer, this register keeps the last key's code until another key is
// pressed. A machine reset does put it back to $FF -- see the repeat block.
reg [7:0] kdata = 8'hff;
reg P0 = 0;
reg [2:0] m77;
reg m132;
reg [3:0] modif;
reg input_strobe;

// Auto-repeat and host-typematic filter state; the logic is with key_stb below.
reg  [8:0] rpt_code = 9'h000;       // PS/2 code of the key whose code repeats
reg  [8:0] last_press = 9'h000;
reg        last_press_v = 1'b0;
wire       dup_press = press_btn && last_press_v && (code == last_press);

// $FD00: b7 is the keycode's 9th bit, b0 is the machine-speed / FM-8 switch,
// and b6:1 are UNDRIVEN and therefore read 1 -- they read 0 here and now do
// not. 77AVEMU builds the register as `byteData=0x7F`, ORs in 0x80 for the 9th
// keycode bit, and clears b0 only when the main CPU is below 1.5 MHz
// (fm77avio.cpp, case FM77AVIO_KEYCODE_PRINTER_CASSETTE), so an idle read is
// $7F where this returned $00.
//
// b0 reports the FM-8 compatibility DIP switch, and the Fujitsu FM-7 System
// Specifications page 22 labels it in the I/O map as 0:1.2M / 1:2M -- it is the
// main CPU's E clock, 1.2 MHz or 2 MHz. Page 38 is the matching prose: one
// switch, set with the power off, moving BOTH CPUs together.
//
// It is now 1, and that is what makes CASSETTES work. The clock mux was
// corrected in 6a7030e so this core really does run its main CPU at 2 MHz, and
// the FM-7 boot ROM's tape path reads $FD00 at $FF44: this returned $7E where
// the reference returns $7F. With b0 right -- and with $FD1D b7 no longer gated
// on drive-ready (f97342d) -- a magazine tape now goes all the way through
// `Searching`, `Found: snake-ap`, and into the running game, matching 77AVEMU's
// own render of the same image.
//
// **It costs Luxsor disk 2**, which goes from 81.9% coverage in 33 colours to
// blank at every frame sampled between 1000 and 2400. Not a phase artifact.
// Ablated: the $FD1D fix alone leaves the gate identical to baseline, and this
// bit alone is what blanks it.
//
// Taken deliberately. 77AVEMU returns $7F here and runs Luxsor fine, so $7F is
// not inherently fatal and the fault is a SECOND bug in this core that the bit
// exposes rather than causes. Three sources and the corrected clock all say 1,
// and it unblocks a 274-image cassette library against one AV title already at
// 58% agreement. Top open item in docs/CONTINUATION.md.
assign MKDATA =
  ~RFD01n ? kdata :
  ~RFD00n ? { P0, 6'b111111,  fm8_switch } : 8'h0;

// $D400 read: scancode bit 8 in b7, and the REST READ AS ONES.
//
// CSP is explicit and is the primary authority for the FM-7 (section 1):
// `retval = (call_read_data8(keyboard,0) != 0) ? 0xff : 0x7f`
// (common-src-project/src/vm/fm7/display.cpp:2168). MAME returns bit 7 alone
// with the rest zero (`(m_current_scancode >> 1) & 0x80`, fujitsu/fm7.cpp:509)
// and this core had followed MAME -- exactly the case REFERENCE.md warns about.
//
// The zeros hung Death Force. The FM-7 aliases the sub I/O page every 16 bytes
// (CSP `(addr - 0xd400) & 0x000f`, which is what subio_alias_block in SDECODE.v
// reproduces), so $D430 reads $D400 here. Death Force's sub program polls the
// FM77AV ALU-busy bit with `LDA $D430 / ANDA #$10 / BEQ` at $c08d -- harmless
// on a real FM-7 because the aliased read returns ones and the branch falls
// through immediately. With b4 reading 0 the sub spun there for the whole run:
// it reached its monitor idle loop but never the `TST $d40a` at $E13B, so BUSY
// stayed set, the main CPU polled $FD05 1,094,760 times against the reference's
// 131,773, disk reads stopped after track 0 and nothing was ever drawn.
//
// Note the main side already did this: $FD00 returns { P0, 6'b111111,
// fm8_switch }. The two halves of the same register disagreed.
assign SKDATA =
  ~KACKNGn ? kdata :
  ~KDATAn ? { P0, 7'b1111111 } : 8'h0;

// Modifier state.
//
// This used to live in the combinational block below and was assigned
// `~press_btn`, i.e. it went TRUE when the modifier was RELEASED, so the shift
// branch could never fire while shift was actually held. Tracking it in a
// clocked block instead makes the polarity explicit and removes a
// read-and-write-in-the-same-comb-block loop.
//
//   alt left = GRAPH, alt right = KANA, ctrl left = CTRL, ctrl right = BREAK
reg shift_h, ctrl_h, graph_h, kana_h, break_h, caps_h;
always @(posedge CLKSYS) begin
  if (~RESETBn) begin
    shift_h <= 1'b0; ctrl_h <= 1'b0; graph_h <= 1'b0; kana_h <= 1'b0;
    break_h <= 1'b0;
    // CAP starts OFF, so a letter types lower case until CAP is pressed: XM7
    // `caps_flag = FALSE` (VM_keyboard.c.txt:1433), CSP `caps_pressed = false`
    // (keyboard.cpp:611), 77AVEMU `state.CAPS=false` (fm77avkeyboard.cpp:210).
    caps_h  <= 1'b0;
  end
  else if (LED_STB) begin
    // 77AVEMU fm77avkeyboard.cpp:590-600, CSP keyboard.cpp:748-757.
    if (LED_VAL[1]) kana_h <= ~LED_VAL[0];
    else            caps_h <= ~LED_VAL[0];
  end
  else if (input_strobe) begin
    case (code)
      9'h012, 9'h059: shift_h <= press_btn;  // shift left / right
      9'h014:         ctrl_h  <= press_btn;  // ctrl left
      9'h011:         graph_h <= press_btn;  // alt left  -> GRAPH
      // KANA is a LOCKING key on the real machine, not a held modifier: CSP
      // toggles it on press and drives a keyboard LED from it
      // (keyboard.cpp:117-125, alongside CAPS which behaves the same way).
      // Holding it would be wrong -- software expects kana mode to persist
      // across keystrokes until it is pressed again.
      9'h111: if (press_btn && !dup_press) kana_h <= ~kana_h;   // alt right -> KANA (lock)
      9'h114:         break_h <= press_btn;       // ctrl right -> BREAK
      // CAP locks the same way. It used to be a key with no effect at all, so
      // the only way to type a capital was SHIFT. XM7 does not toggle it in scan
      // mode (keyboard_make, VM_keyboard.c.txt:2059-2064): there the key is just
      // scan code $55 and the title keeps its own state.
      9'h058: if (press_btn && !dup_press && KEY_CODING != 2'd2) caps_h <= ~caps_h;
    endcase
  end
end

// BREAK is a key, not a character: it drives FIRQ on the main CPU and reads
// back on $fd04 bit 1, and sends no scancode. MAME asserts M6809_FIRQ_LINE and
// sets its break flag together (fm7.cpp:1183-1189); TIMER.v already ANDs
// BREAKn into FIRQn and reports it, so wiring the key here is the whole fix.
assign BREAKn = ~break_h;
assign CAPS   = caps_h;
assign KANA   = kana_h;

// Table lookup: a pure function of the key event and the modifier state. NO_KEY
// is not a code any table produces -- the PF keys are $101-$10a -- and means
// "no entry in this mode": such a key sends nothing. This used to be an
// inferred latch, so a key with no entry strobed whatever it last held.
localparam [8:0] NO_KEY = 9'h1ff;
reg        lk_P0;
reg  [7:0] lk_kdata;
wire       lk_hit = ({ lk_P0, lk_kdata } != NO_KEY);

always @* begin
  { lk_P0, lk_kdata } = NO_KEY;

  if (input_strobe) begin

    // Modifier precedence is CTRL > GRAPH > KANA > plain, with SHIFT selecting
    // the "_shift" variant within each. That is exactly CSP's order in
    // KEYBOARD::scan2fmkeycode (keyboard.cpp:157-183), and it matters: with
    // both CTRL and GRAPH down a real machine sends the control code.
    //
    // The tables below are transcribed from
    // refs/common-src-project/src/vm/fm7/keyboard_tables.h, which is keyed on
    // the FM-7's own physical key number ("phy", an index into vk_matrix_106).
    // Our codes are PS/2 sets, so each entry is translated through the same
    // PS/2 -> physical-key correspondence the unshifted table below already
    // establishes. Keys the FM-7 has and a PS/2 keyboard does not -- KANJI,
    // CONVERT/NONCONVERT, and the keypad's '=' and ',' (phy $3d, $41) -- have
    // no entry here, which is why some phy numbers are absent. (The JIS ろ
    // key, phy $34, IS mapped: see its four PS/2 codes below.)
    //
    // The rest of the numeric keypad (phy $36-$47) IS mapped. PS/2 keypad
    // 8/4/6/2 send $75/$6b/$74/$72 -- the cursor keys' codes WITHOUT the E0
    // prefix -- so they only match as the 9-bit {extended, code}. Unmapped,
    // they fell through every table and strobed a stale kdata, which is why
    // keypad digits typed nothing and Dig Dug (8/4/6/2 to move) could not be
    // played. CSP gives every keypad key the same code as its main-keyboard
    // twin in the plain, shift and kana tables, a distinct semigraphic under
    // GRAPH, and nothing under CTRL.

    // CTRL. For the letters this is just code & $1f; the rest are the JIS
    // punctuation positions that carry the remaining control codes.
    if (ctrl_h && press_btn) begin
      case (code)
        9'h15: begin { lk_P0, lk_kdata } = 9'h11; end // ctrl-Q
        9'h1d: begin { lk_P0, lk_kdata } = 9'h17; end // ctrl-W
        9'h24: begin { lk_P0, lk_kdata } = 9'h05; end // ctrl-E
        9'h2d: begin { lk_P0, lk_kdata } = 9'h12; end // ctrl-R
        9'h2c: begin { lk_P0, lk_kdata } = 9'h14; end // ctrl-T
        9'h35: begin { lk_P0, lk_kdata } = 9'h19; end // ctrl-Y
        9'h3c: begin { lk_P0, lk_kdata } = 9'h15; end // ctrl-U
        9'h43: begin { lk_P0, lk_kdata } = 9'h09; end // ctrl-I
        9'h44: begin { lk_P0, lk_kdata } = 9'h0f; end // ctrl-O
        9'h4d: begin { lk_P0, lk_kdata } = 9'h10; end // ctrl-P
        9'h1c: begin { lk_P0, lk_kdata } = 9'h01; end // ctrl-A
        9'h1b: begin { lk_P0, lk_kdata } = 9'h13; end // ctrl-S
        9'h23: begin { lk_P0, lk_kdata } = 9'h04; end // ctrl-D
        9'h2b: begin { lk_P0, lk_kdata } = 9'h06; end // ctrl-F
        9'h34: begin { lk_P0, lk_kdata } = 9'h07; end // ctrl-G
        9'h33: begin { lk_P0, lk_kdata } = 9'h08; end // ctrl-H
        9'h3b: begin { lk_P0, lk_kdata } = 9'h0a; end // ctrl-J
        9'h42: begin { lk_P0, lk_kdata } = 9'h0b; end // ctrl-K
        9'h4b: begin { lk_P0, lk_kdata } = 9'h0c; end // ctrl-L
        9'h1a: begin { lk_P0, lk_kdata } = 9'h1a; end // ctrl-Z
        9'h22: begin { lk_P0, lk_kdata } = 9'h18; end // ctrl-X
        9'h21: begin { lk_P0, lk_kdata } = 9'h03; end // ctrl-C
        9'h2a: begin { lk_P0, lk_kdata } = 9'h16; end // ctrl-V
        9'h32: begin { lk_P0, lk_kdata } = 9'h02; end // ctrl-B
        9'h31: begin { lk_P0, lk_kdata } = 9'h0e; end // ctrl-N
        9'h3a: begin { lk_P0, lk_kdata } = 9'h0d; end // ctrl-M

        9'h54: begin { lk_P0, lk_kdata } = 9'h00; end // ctrl-@ -> NUL
        9'h5b: begin { lk_P0, lk_kdata } = 9'h1b; end // ctrl-[ -> ESC
        9'h0e: begin { lk_P0, lk_kdata } = 9'h1d; end // ctrl-] -> GS
        // CTRL sends the key's displayed code less $40, and the control-mode drawing
        // marks '@ [ ] ^ yen _' beside the letters (System Specifications 1.9.9
        // p.1-34): '^' ($5E) is RS, yen ($5C) is FS, and '-' ($2D) sends nothing.
        // XM7's ctrl_key_table, which CSP copies, puts both codes one key to the left,
        // on '-' and '^'; the manual's drawing wins. ('_' is the ro key, phy $34.)
        9'h55: begin { lk_P0, lk_kdata } = 9'h1e; end // ctrl-^ -> RS
        9'h5d: begin { lk_P0, lk_kdata } = 9'h1c; end // ctrl-yen -> FS
        9'h013: begin { lk_P0, lk_kdata } = 9'h01f; end // ctrl-_ (ro key) -> US
        9'h061: begin { lk_P0, lk_kdata } = 9'h01f; end // ctrl-_ (ro key) -> US
        9'h051: begin { lk_P0, lk_kdata } = 9'h01f; end // ctrl-_ (ro key) -> US
        9'h169: begin { lk_P0, lk_kdata } = 9'h01f; end // ctrl-_ (ro key) -> US
      endcase
    end

    // GRAPH. The FM-7's semigraphics set, $80-$fd. graph_shift_key is
    // byte-identical to graph_key except for the four cursor keys and the
    // function keys, so the differences are folded in inline rather than
    // duplicating a 50-entry table.
    else if (graph_h && press_btn) begin
      case (code)
        // ESC is drawn on the GRAPH layout (1.9.8 p.1-33), and XM7 gives it $1B in
        // every mode, shifted or not. It used to be in the plain table only.
        9'h76: begin { lk_P0, lk_kdata } = 9'h01b; end // esc
        9'h16: begin { lk_P0, lk_kdata } = 9'h0f9; end // 1
        9'h1e: begin { lk_P0, lk_kdata } = 9'h0fa; end // 2
        9'h26: begin { lk_P0, lk_kdata } = 9'h0fb; end // 3
        9'h25: begin { lk_P0, lk_kdata } = 9'h0fc; end // 4
        9'h2e: begin { lk_P0, lk_kdata } = 9'h0f2; end // 5
        9'h36: begin { lk_P0, lk_kdata } = 9'h0f3; end // 6
        9'h3d: begin { lk_P0, lk_kdata } = 9'h0f4; end // 7
        9'h3e: begin { lk_P0, lk_kdata } = 9'h0f5; end // 8
        9'h46: begin { lk_P0, lk_kdata } = 9'h0f6; end // 9
        9'h45: begin { lk_P0, lk_kdata } = 9'h0f7; end // 0
        9'h4e: begin { lk_P0, lk_kdata } = 9'h08c; end // -
        9'h55: begin { lk_P0, lk_kdata } = 9'h08b; end // ^
        9'h5d: begin { lk_P0, lk_kdata } = 9'h0f1; end // \
        9'h66: begin { lk_P0, lk_kdata } = 9'h008; end // backspace
        9'h0d: begin { lk_P0, lk_kdata } = 9'h009; end // tab

        9'h15: begin { lk_P0, lk_kdata } = 9'h0fd; end // q
        9'h1d: begin { lk_P0, lk_kdata } = 9'h0f8; end // w
        9'h24: begin { lk_P0, lk_kdata } = 9'h0e4; end // e
        9'h2d: begin { lk_P0, lk_kdata } = 9'h0e5; end // r
        9'h2c: begin { lk_P0, lk_kdata } = 9'h09c; end // t
        9'h35: begin { lk_P0, lk_kdata } = 9'h09d; end // y
        9'h3c: begin { lk_P0, lk_kdata } = 9'h0f0; end // u
        9'h43: begin { lk_P0, lk_kdata } = 9'h0e8; end // i
        9'h44: begin { lk_P0, lk_kdata } = 9'h0e9; end // o
        9'h4d: begin { lk_P0, lk_kdata } = 9'h08d; end // p
        9'h54: begin { lk_P0, lk_kdata } = 9'h08a; end // @
        9'h5b: begin { lk_P0, lk_kdata } = 9'h0ed; end // [
        9'h5a: begin { lk_P0, lk_kdata } = 9'h00d; end // enter

        9'h1c: begin { lk_P0, lk_kdata } = 9'h095; end // a
        9'h1b: begin { lk_P0, lk_kdata } = 9'h096; end // s
        9'h23: begin { lk_P0, lk_kdata } = 9'h0e6; end // d
        9'h2b: begin { lk_P0, lk_kdata } = 9'h0e7; end // f
        9'h34: begin { lk_P0, lk_kdata } = 9'h09e; end // g
        9'h33: begin { lk_P0, lk_kdata } = 9'h09f; end // h
        9'h3b: begin { lk_P0, lk_kdata } = 9'h0ea; end // j
        9'h42: begin { lk_P0, lk_kdata } = 9'h0eb; end // k
        9'h4b: begin { lk_P0, lk_kdata } = 9'h08e; end // l
        9'h4c: begin { lk_P0, lk_kdata } = 9'h099; end // ;
        9'h52: begin { lk_P0, lk_kdata } = 9'h094; end // :
        9'h0e: begin { lk_P0, lk_kdata } = 9'h0ec; end // ]

        9'h1a: begin { lk_P0, lk_kdata } = 9'h080; end // z
        9'h22: begin { lk_P0, lk_kdata } = 9'h081; end // x
        9'h21: begin { lk_P0, lk_kdata } = 9'h082; end // c
        9'h2a: begin { lk_P0, lk_kdata } = 9'h083; end // v
        9'h32: begin { lk_P0, lk_kdata } = 9'h084; end // b
        9'h31: begin { lk_P0, lk_kdata } = 9'h085; end // n
        9'h3a: begin { lk_P0, lk_kdata } = 9'h086; end // m
        9'h41: begin { lk_P0, lk_kdata } = 9'h087; end // ,
        9'h49: begin { lk_P0, lk_kdata } = 9'h088; end // .
        9'h4a: begin { lk_P0, lk_kdata } = 9'h097; end // /
        9'h013: begin { lk_P0, lk_kdata } = 9'h0e0; end // _ (ro key) semigraphic, shifted too
        9'h061: begin { lk_P0, lk_kdata } = 9'h0e0; end // _ (ro key) semigraphic, shifted too
        9'h051: begin { lk_P0, lk_kdata } = 9'h0e0; end // _ (ro key) semigraphic, shifted too
        9'h169: begin { lk_P0, lk_kdata } = 9'h0e0; end // _ (ro key) semigraphic, shifted too
        // The keypad keys are their own physical keys on an FM-7 (phy $36-$47)
        // and graph_key gives them their own semigraphics -- keypad '/' is $91,
        // not the main '/' key's $97. The unshifted table types the same
        // character for both; under GRAPH they differ. graph_shift_key is
        // identical for the keypad, and neither has an entry for keypad 0 or '.'.
        9'h14a: begin { lk_P0, lk_kdata } = 9'h091; end // keypad /
        9'h07c: begin { lk_P0, lk_kdata } = 9'h098; end // keypad *
        9'h079: begin { lk_P0, lk_kdata } = 9'h099; end // keypad +
        9'h07b: begin { lk_P0, lk_kdata } = 9'h0ee; end // keypad -
        9'h06c: begin { lk_P0, lk_kdata } = 9'h0e1; end // keypad 7
        9'h075: begin { lk_P0, lk_kdata } = 9'h0e2; end // keypad 8
        9'h07d: begin { lk_P0, lk_kdata } = 9'h0e3; end // keypad 9
        9'h06b: begin { lk_P0, lk_kdata } = 9'h093; end // keypad 4
        9'h073: begin { lk_P0, lk_kdata } = 9'h08f; end // keypad 5
        9'h074: begin { lk_P0, lk_kdata } = 9'h092; end // keypad 6
        9'h069: begin { lk_P0, lk_kdata } = 9'h09a; end // keypad 1
        9'h072: begin { lk_P0, lk_kdata } = 9'h090; end // keypad 2
        9'h07a: begin { lk_P0, lk_kdata } = 9'h09b; end // keypad 3
        9'h15a: begin { lk_P0, lk_kdata } = 9'h00d; end // keypad enter

        9'h29: begin { lk_P0, lk_kdata } = 9'h020; end // spacebar
        9'h170: begin { lk_P0, lk_kdata } = 9'h012; end // insert
        9'h17d: begin { lk_P0, lk_kdata } = 9'h005; end // page up  (EL)
        9'h17a: begin { lk_P0, lk_kdata } = 9'h00c; end // page down (CLS)
        9'h171: begin { lk_P0, lk_kdata } = 9'h07f; end // delete
        9'h16c: begin { lk_P0, lk_kdata } = 9'h00b; end // home

        // The four cursor keys are the only entries where graph_shift_key
        // differs from graph_key.
        9'h175: begin { lk_P0, lk_kdata } = shift_h ? 9'h019 : 9'h01e; end // up
        9'h172: begin { lk_P0, lk_kdata } = shift_h ? 9'h01a : 9'h01f; end // down
        9'h16b: begin { lk_P0, lk_kdata } = shift_h ? 9'h002 : 9'h01d; end // left
        9'h174: begin { lk_P0, lk_kdata } = shift_h ? 9'h006 : 9'h01c; end // right

        // graph_shift_key has no function-key entries at all.
        9'h05: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h101; end // f1
        9'h06: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h102; end // f2
        9'h04: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h103; end // f3
        9'h0c: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h104; end // f4
        9'h03: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h105; end // f5
        9'h0b: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h106; end // f6
        9'h83: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h107; end // f7
        9'h0a: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h108; end // f8
        9'h01: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h109; end // f9
        9'h09: begin if (!shift_h) { lk_P0, lk_kdata } = 9'h10a; end // f10
      endcase
    end

    // KANA (locking). Half-width katakana, JIS X 0201 $a1-$df. Shifted gives
    // the small kana and the two voicing marks, which is a genuinely different
    // and much smaller table, so it is kept separate.
    else if (kana_h && shift_h && press_btn) begin
      case (code)
        9'h76: begin { lk_P0, lk_kdata } = 9'h01b; end // esc
        9'h26: begin { lk_P0, lk_kdata } = 9'h0a7; end // 3 -> small a
        9'h25: begin { lk_P0, lk_kdata } = 9'h0a9; end // 4 -> small i
        9'h2e: begin { lk_P0, lk_kdata } = 9'h0aa; end // 5 -> small u
        9'h36: begin { lk_P0, lk_kdata } = 9'h0ab; end // 6 -> small e
        9'h3d: begin { lk_P0, lk_kdata } = 9'h0ac; end // 7 -> small o
        9'h3e: begin { lk_P0, lk_kdata } = 9'h0ad; end // 8 -> small ya
        9'h46: begin { lk_P0, lk_kdata } = 9'h0ae; end // 9 -> small yu
        9'h45: begin { lk_P0, lk_kdata } = 9'h0a6; end // 0 -> small wo
        9'h24: begin { lk_P0, lk_kdata } = 9'h0a8; end // e -> small yo
        9'h5b: begin { lk_P0, lk_kdata } = 9'h0a2; end // [ -> opening bracket
        9'h0e: begin { lk_P0, lk_kdata } = 9'h0a3; end // ] -> closing bracket
        9'h1a: begin { lk_P0, lk_kdata } = 9'h0af; end // z -> small tsu
        9'h41: begin { lk_P0, lk_kdata } = 9'h0a4; end // , -> ideographic comma
        9'h49: begin { lk_P0, lk_kdata } = 9'h0a1; end // . -> ideographic full stop
        9'h4a: begin { lk_P0, lk_kdata } = 9'h0a5; end // / -> middle dot
        // The keypad is unaffected by KANA: kana_shift_key gives every keypad
        // key the same character as the plain table.
        9'h14a: begin { lk_P0, lk_kdata } = 9'h02f; end // keypad / (phy $37) stays '/'
        9'h07c: begin { lk_P0, lk_kdata } = 9'h02a; end // keypad *
        9'h079: begin { lk_P0, lk_kdata } = 9'h02b; end // keypad +
        9'h07b: begin { lk_P0, lk_kdata } = 9'h02d; end // keypad -
        9'h06c: begin { lk_P0, lk_kdata } = 9'h037; end // keypad 7
        9'h075: begin { lk_P0, lk_kdata } = 9'h038; end // keypad 8
        9'h07d: begin { lk_P0, lk_kdata } = 9'h039; end // keypad 9
        9'h06b: begin { lk_P0, lk_kdata } = 9'h034; end // keypad 4
        9'h073: begin { lk_P0, lk_kdata } = 9'h035; end // keypad 5
        9'h074: begin { lk_P0, lk_kdata } = 9'h036; end // keypad 6
        9'h069: begin { lk_P0, lk_kdata } = 9'h031; end // keypad 1
        9'h072: begin { lk_P0, lk_kdata } = 9'h032; end // keypad 2
        9'h07a: begin { lk_P0, lk_kdata } = 9'h033; end // keypad 3
        9'h070: begin { lk_P0, lk_kdata } = 9'h030; end // keypad 0
        9'h071: begin { lk_P0, lk_kdata } = 9'h02e; end // keypad .
        9'h15a: begin { lk_P0, lk_kdata } = 9'h00d; end // keypad enter

        9'h66: begin { lk_P0, lk_kdata } = 9'h008; end // backspace
        9'h0d: begin { lk_P0, lk_kdata } = 9'h009; end // tab
        9'h5a: begin { lk_P0, lk_kdata } = 9'h00d; end // enter
        9'h29: begin { lk_P0, lk_kdata } = 9'h020; end // spacebar
        9'h170: begin { lk_P0, lk_kdata } = 9'h012; end // insert
        9'h17d: begin { lk_P0, lk_kdata } = 9'h005; end // page up
        9'h17a: begin { lk_P0, lk_kdata } = 9'h00c; end // page down
        9'h171: begin { lk_P0, lk_kdata } = 9'h07f; end // delete
        9'h16c: begin { lk_P0, lk_kdata } = 9'h00b; end // home
        9'h175: begin { lk_P0, lk_kdata } = 9'h019; end // up
        9'h172: begin { lk_P0, lk_kdata } = 9'h01a; end // down
        9'h16b: begin { lk_P0, lk_kdata } = 9'h002; end // left
        9'h174: begin { lk_P0, lk_kdata } = 9'h006; end // right
      endcase
    end

    else if (kana_h && press_btn) begin
      case (code)
        9'h76: begin { lk_P0, lk_kdata } = 9'h01b; end // esc
        9'h16: begin { lk_P0, lk_kdata } = 9'h0c7; end // 1 -> nu
        9'h1e: begin { lk_P0, lk_kdata } = 9'h0cc; end // 2 -> fu
        9'h26: begin { lk_P0, lk_kdata } = 9'h0b1; end // 3 -> a
        9'h25: begin { lk_P0, lk_kdata } = 9'h0b3; end // 4 -> u
        9'h2e: begin { lk_P0, lk_kdata } = 9'h0b4; end // 5 -> e
        9'h36: begin { lk_P0, lk_kdata } = 9'h0b5; end // 6 -> o
        9'h3d: begin { lk_P0, lk_kdata } = 9'h0d4; end // 7 -> ya
        9'h3e: begin { lk_P0, lk_kdata } = 9'h0d5; end // 8 -> yu
        9'h46: begin { lk_P0, lk_kdata } = 9'h0d6; end // 9 -> yo
        9'h45: begin { lk_P0, lk_kdata } = 9'h0dc; end // 0 -> wa
        9'h4e: begin { lk_P0, lk_kdata } = 9'h0ce; end // - -> ho
        9'h55: begin { lk_P0, lk_kdata } = 9'h0cd; end // ^ -> he
        9'h5d: begin { lk_P0, lk_kdata } = 9'h0b0; end // \ -> prolonged sound mark
        9'h66: begin { lk_P0, lk_kdata } = 9'h008; end // backspace
        9'h0d: begin { lk_P0, lk_kdata } = 9'h009; end // tab

        9'h15: begin { lk_P0, lk_kdata } = 9'h0c0; end // q -> ta
        9'h1d: begin { lk_P0, lk_kdata } = 9'h0c3; end // w -> te
        9'h24: begin { lk_P0, lk_kdata } = 9'h0b2; end // e -> i
        9'h2d: begin { lk_P0, lk_kdata } = 9'h0bd; end // r -> su
        9'h2c: begin { lk_P0, lk_kdata } = 9'h0b6; end // t -> ka
        9'h35: begin { lk_P0, lk_kdata } = 9'h0dd; end // y -> n
        9'h3c: begin { lk_P0, lk_kdata } = 9'h0c5; end // u -> na
        9'h43: begin { lk_P0, lk_kdata } = 9'h0c6; end // i -> ni
        9'h44: begin { lk_P0, lk_kdata } = 9'h0d7; end // o -> ra
        9'h4d: begin { lk_P0, lk_kdata } = 9'h0be; end // p -> se
        9'h54: begin { lk_P0, lk_kdata } = 9'h0de; end // @ -> voiced mark
        9'h5b: begin { lk_P0, lk_kdata } = 9'h0df; end // [ -> semi-voiced mark
        9'h5a: begin { lk_P0, lk_kdata } = 9'h00d; end // enter

        9'h1c: begin { lk_P0, lk_kdata } = 9'h0c1; end // a -> chi
        9'h1b: begin { lk_P0, lk_kdata } = 9'h0c4; end // s -> to
        9'h23: begin { lk_P0, lk_kdata } = 9'h0bc; end // d -> shi
        9'h2b: begin { lk_P0, lk_kdata } = 9'h0ca; end // f -> ha
        9'h34: begin { lk_P0, lk_kdata } = 9'h0b7; end // g -> ki
        9'h33: begin { lk_P0, lk_kdata } = 9'h0b8; end // h -> ku
        9'h3b: begin { lk_P0, lk_kdata } = 9'h0cf; end // j -> ma
        9'h42: begin { lk_P0, lk_kdata } = 9'h0c9; end // k -> no
        9'h4b: begin { lk_P0, lk_kdata } = 9'h0d8; end // l -> ri
        9'h4c: begin { lk_P0, lk_kdata } = 9'h0da; end // ; -> re
        9'h52: begin { lk_P0, lk_kdata } = 9'h0b9; end // : -> ke
        9'h0e: begin { lk_P0, lk_kdata } = 9'h0d1; end // ] -> mu

        9'h1a: begin { lk_P0, lk_kdata } = 9'h0c2; end // z -> tsu
        9'h22: begin { lk_P0, lk_kdata } = 9'h0bb; end // x -> sa
        9'h21: begin { lk_P0, lk_kdata } = 9'h0bf; end // c -> so
        9'h2a: begin { lk_P0, lk_kdata } = 9'h0cb; end // v -> hi
        9'h32: begin { lk_P0, lk_kdata } = 9'h0ba; end // b -> ko
        9'h31: begin { lk_P0, lk_kdata } = 9'h0d0; end // n -> mi
        9'h3a: begin { lk_P0, lk_kdata } = 9'h0d3; end // m -> mo
        9'h41: begin { lk_P0, lk_kdata } = 9'h0c8; end // , -> ne
        9'h49: begin { lk_P0, lk_kdata } = 9'h0d9; end // . -> ru
        9'h4a: begin { lk_P0, lk_kdata } = 9'h0d2; end // / -> me
        9'h013: begin { lk_P0, lk_kdata } = 9'h0db; end // ro key -> ro (KANA+SHIFT has none)
        9'h061: begin { lk_P0, lk_kdata } = 9'h0db; end // ro key -> ro (KANA+SHIFT has none)
        9'h051: begin { lk_P0, lk_kdata } = 9'h0db; end // ro key -> ro (KANA+SHIFT has none)
        9'h169: begin { lk_P0, lk_kdata } = 9'h0db; end // ro key -> ro (KANA+SHIFT has none)
        9'h14a: begin { lk_P0, lk_kdata } = 9'h02f; end // keypad / (phy $37) stays '/'
        9'h07c: begin { lk_P0, lk_kdata } = 9'h02a; end // keypad *
        9'h079: begin { lk_P0, lk_kdata } = 9'h02b; end // keypad +
        9'h07b: begin { lk_P0, lk_kdata } = 9'h02d; end // keypad -
        9'h06c: begin { lk_P0, lk_kdata } = 9'h037; end // keypad 7
        9'h075: begin { lk_P0, lk_kdata } = 9'h038; end // keypad 8
        9'h07d: begin { lk_P0, lk_kdata } = 9'h039; end // keypad 9
        9'h06b: begin { lk_P0, lk_kdata } = 9'h034; end // keypad 4
        9'h073: begin { lk_P0, lk_kdata } = 9'h035; end // keypad 5
        9'h074: begin { lk_P0, lk_kdata } = 9'h036; end // keypad 6
        9'h069: begin { lk_P0, lk_kdata } = 9'h031; end // keypad 1
        9'h072: begin { lk_P0, lk_kdata } = 9'h032; end // keypad 2
        9'h07a: begin { lk_P0, lk_kdata } = 9'h033; end // keypad 3
        9'h070: begin { lk_P0, lk_kdata } = 9'h030; end // keypad 0
        9'h071: begin { lk_P0, lk_kdata } = 9'h02e; end // keypad .
        9'h15a: begin { lk_P0, lk_kdata } = 9'h00d; end // keypad enter

        9'h29: begin { lk_P0, lk_kdata } = 9'h020; end // spacebar
        9'h170: begin { lk_P0, lk_kdata } = 9'h012; end // insert
        9'h17d: begin { lk_P0, lk_kdata } = 9'h005; end // page up
        9'h17a: begin { lk_P0, lk_kdata } = 9'h00c; end // page down
        9'h171: begin { lk_P0, lk_kdata } = 9'h07f; end // delete
        9'h16c: begin { lk_P0, lk_kdata } = 9'h00b; end // home
        9'h175: begin { lk_P0, lk_kdata } = 9'h01e; end // up
        9'h172: begin { lk_P0, lk_kdata } = 9'h01f; end // down
        9'h16b: begin { lk_P0, lk_kdata } = 9'h01d; end // left
        9'h174: begin { lk_P0, lk_kdata } = 9'h01c; end // right

        9'h05: begin { lk_P0, lk_kdata } = 9'h101; end // f1
        9'h06: begin { lk_P0, lk_kdata } = 9'h102; end // f2
        9'h04: begin { lk_P0, lk_kdata } = 9'h103; end // f3
        9'h0c: begin { lk_P0, lk_kdata } = 9'h104; end // f4
        9'h03: begin { lk_P0, lk_kdata } = 9'h105; end // f5
        9'h0b: begin { lk_P0, lk_kdata } = 9'h106; end // f6
        9'h83: begin { lk_P0, lk_kdata } = 9'h107; end // f7
        9'h0a: begin { lk_P0, lk_kdata } = 9'h108; end // f8
        9'h01: begin { lk_P0, lk_kdata } = 9'h109; end // f9
        9'h09: begin { lk_P0, lk_kdata } = 9'h10a; end // f10
      endcase
    end

    // SHIFT. JIS layout, matching the unshifted table below: the codes here are
    // what the FM-7 keyboard MCU sends, i.e. plain ASCII for these keys.
    else if (shift_h && press_btn) begin
      case (code)
        9'h1c: begin { lk_P0, lk_kdata } = 9'h41; end // A
        9'h32: begin { lk_P0, lk_kdata } = 9'h42; end // B
        9'h21: begin { lk_P0, lk_kdata } = 9'h43; end // C
        9'h23: begin { lk_P0, lk_kdata } = 9'h44; end // D
        9'h24: begin { lk_P0, lk_kdata } = 9'h45; end // E
        9'h2b: begin { lk_P0, lk_kdata } = 9'h46; end // F
        9'h34: begin { lk_P0, lk_kdata } = 9'h47; end // G
        9'h33: begin { lk_P0, lk_kdata } = 9'h48; end // H
        9'h43: begin { lk_P0, lk_kdata } = 9'h49; end // I
        9'h3b: begin { lk_P0, lk_kdata } = 9'h4a; end // J
        9'h42: begin { lk_P0, lk_kdata } = 9'h4b; end // K
        9'h4b: begin { lk_P0, lk_kdata } = 9'h4c; end // L
        9'h3a: begin { lk_P0, lk_kdata } = 9'h4d; end // M
        9'h31: begin { lk_P0, lk_kdata } = 9'h4e; end // N
        9'h44: begin { lk_P0, lk_kdata } = 9'h4f; end // O
        9'h4d: begin { lk_P0, lk_kdata } = 9'h50; end // P
        9'h15: begin { lk_P0, lk_kdata } = 9'h51; end // Q
        9'h2d: begin { lk_P0, lk_kdata } = 9'h52; end // R
        9'h1b: begin { lk_P0, lk_kdata } = 9'h53; end // S
        9'h2c: begin { lk_P0, lk_kdata } = 9'h54; end // T
        9'h3c: begin { lk_P0, lk_kdata } = 9'h55; end // U
        9'h2a: begin { lk_P0, lk_kdata } = 9'h56; end // V
        9'h1d: begin { lk_P0, lk_kdata } = 9'h57; end // W
        9'h22: begin { lk_P0, lk_kdata } = 9'h58; end // X
        9'h35: begin { lk_P0, lk_kdata } = 9'h59; end // Y
        9'h1a: begin { lk_P0, lk_kdata } = 9'h5a; end // Z

        // JIS number row: 1..9 give ! " # $ % & ' ( ) ; shift-0 is unassigned.
        9'h16: begin { lk_P0, lk_kdata } = 9'h21; end // !
        9'h1e: begin { lk_P0, lk_kdata } = 9'h22; end // "
        9'h26: begin { lk_P0, lk_kdata } = 9'h23; end // #
        9'h25: begin { lk_P0, lk_kdata } = 9'h24; end // $
        9'h2e: begin { lk_P0, lk_kdata } = 9'h25; end // %
        9'h36: begin { lk_P0, lk_kdata } = 9'h26; end // &
        9'h3d: begin { lk_P0, lk_kdata } = 9'h27; end // '
        9'h3e: begin { lk_P0, lk_kdata } = 9'h28; end // (
        9'h46: begin { lk_P0, lk_kdata } = 9'h29; end // )

        9'h4e: begin { lk_P0, lk_kdata } = 9'h3d; end // - -> =
        9'h55: begin { lk_P0, lk_kdata } = 9'h7e; end // ^ -> ~
        9'h5d: begin { lk_P0, lk_kdata } = 9'h7c; end // \ -> |
        9'h54: begin { lk_P0, lk_kdata } = 9'h60; end // @ -> `
        9'h5b: begin { lk_P0, lk_kdata } = 9'h7b; end // [ -> {
        9'h0e: begin { lk_P0, lk_kdata } = 9'h7d; end // ] -> }
        9'h4c: begin { lk_P0, lk_kdata } = 9'h2b; end // ; -> +
        9'h52: begin { lk_P0, lk_kdata } = 9'h2a; end // : -> *
        9'h41: begin { lk_P0, lk_kdata } = 9'h3c; end // , -> <
        9'h49: begin { lk_P0, lk_kdata } = 9'h3e; end // . -> >
        9'h4a: begin { lk_P0, lk_kdata } = 9'h3f; end // / -> ?
        9'h013: begin { lk_P0, lk_kdata } = 9'h05f; end // ro key -> _
        9'h061: begin { lk_P0, lk_kdata } = 9'h05f; end // ro key -> _
        9'h051: begin { lk_P0, lk_kdata } = 9'h05f; end // ro key -> _
        9'h169: begin { lk_P0, lk_kdata } = 9'h05f; end // ro key -> _

        9'h29: begin { lk_P0, lk_kdata } = 9'h20; end // spacebar
        9'h5a: begin { lk_P0, lk_kdata } = 9'h0d; end // enter

        // The keypad ignores SHIFT: standard_shift_key is identical to
        // standard_key for phy $36-$47.
        9'h14a: begin { lk_P0, lk_kdata } = 9'h2f; end // keypad /
        9'h07c: begin { lk_P0, lk_kdata } = 9'h2a; end // keypad *
        9'h079: begin { lk_P0, lk_kdata } = 9'h2b; end // keypad +
        9'h07b: begin { lk_P0, lk_kdata } = 9'h2d; end // keypad -
        9'h06c: begin { lk_P0, lk_kdata } = 9'h37; end // keypad 7
        9'h075: begin { lk_P0, lk_kdata } = 9'h38; end // keypad 8
        9'h07d: begin { lk_P0, lk_kdata } = 9'h39; end // keypad 9
        9'h06b: begin { lk_P0, lk_kdata } = 9'h34; end // keypad 4
        9'h073: begin { lk_P0, lk_kdata } = 9'h35; end // keypad 5
        9'h074: begin { lk_P0, lk_kdata } = 9'h36; end // keypad 6
        9'h069: begin { lk_P0, lk_kdata } = 9'h31; end // keypad 1
        9'h072: begin { lk_P0, lk_kdata } = 9'h32; end // keypad 2
        9'h07a: begin { lk_P0, lk_kdata } = 9'h33; end // keypad 3
        9'h070: begin { lk_P0, lk_kdata } = 9'h30; end // keypad 0
        9'h071: begin { lk_P0, lk_kdata } = 9'h2e; end // keypad .
        9'h15a: begin { lk_P0, lk_kdata } = 9'h0d; end // keypad enter

        // ESC, BS, TAB and the editing keys have no upper legend, and SHIFT gives a
        // key's upper legend (1.9.6 p.1-32), so SHIFT leaves their code alone -- all
        // but the four cursor keys, which SHIFT turns into $19/$02/$1A/$06. F-BASIC's
        // sub-system acts on those as 20-dot cursor moves (F-BASIC Phase III Table
        // 3-6-1, printed p.220). XM7's norm_key_table agrees with every entry below;
        // they all used to send nothing while SHIFT was held.
        9'h76: begin { lk_P0, lk_kdata } = 9'h1b; end // esc
        9'h66: begin { lk_P0, lk_kdata } = 9'h08; end // backspace
        9'h0d: begin { lk_P0, lk_kdata } = 9'h09; end // tab
        9'h170: begin { lk_P0, lk_kdata } = 9'h12; end // insert
        9'h171: begin { lk_P0, lk_kdata } = 9'h7f; end // delete
        9'h16c: begin { lk_P0, lk_kdata } = 9'h0b; end // home
        9'h17d: begin { lk_P0, lk_kdata } = 9'h05; end // page up (EL)
        9'h17a: begin { lk_P0, lk_kdata } = 9'h0c; end // page down (CLS)
        9'h175: begin { lk_P0, lk_kdata } = 9'h19; end // up
        9'h16b: begin { lk_P0, lk_kdata } = 9'h02; end // left
        9'h172: begin { lk_P0, lk_kdata } = 9'h1a; end // down
        9'h174: begin { lk_P0, lk_kdata } = 9'h06; end // right
      endcase
    end
    // normal
    else if (press_btn) begin
		  case (code)
	      9'h76: begin { lk_P0, lk_kdata } = 9'h1b; end // esc ??
	      9'h05: begin { lk_P0, lk_kdata } = 9'h101; end // f1
	      9'h06: begin { lk_P0, lk_kdata } = 9'h102; end // f2
	      9'h04: begin { lk_P0, lk_kdata } = 9'h103; end // f3
	      9'h0c: begin { lk_P0, lk_kdata } = 9'h104; end // f4
	      9'h03: begin { lk_P0, lk_kdata } = 9'h105; end // f5
	      9'h0b: begin { lk_P0, lk_kdata } = 9'h106; end // f6
	      9'h83: begin { lk_P0, lk_kdata } = 9'h107; end // f7
	      9'h0a: begin { lk_P0, lk_kdata } = 9'h108; end // f8
	      9'h01: begin { lk_P0, lk_kdata } = 9'h109; end // f9
	      9'h09: begin { lk_P0, lk_kdata } = 9'h10a; end // f10

	      9'h16: begin { lk_P0, lk_kdata } = 9'h31; end // 1
	      9'h1e: begin { lk_P0, lk_kdata } = 9'h32; end // 2
	      9'h26: begin { lk_P0, lk_kdata } = 9'h33; end // 3
	      9'h25: begin { lk_P0, lk_kdata } = 9'h34; end // 4
	      9'h2e: begin { lk_P0, lk_kdata } = 9'h35; end // 5
	      9'h36: begin { lk_P0, lk_kdata } = 9'h36; end // 6
	      9'h3d: begin { lk_P0, lk_kdata } = 9'h37; end // 7
	      9'h3e: begin { lk_P0, lk_kdata } = 9'h38; end // 8
	      9'h46: begin { lk_P0, lk_kdata } = 9'h39; end // 9
	      9'h45: begin { lk_P0, lk_kdata } = 9'h30; end // 0
				9'h4e: begin { lk_P0, lk_kdata } = 9'h2d; end // -
	      9'h55: begin { lk_P0, lk_kdata } = 9'h5e; end // =
	      9'h5d: begin { lk_P0, lk_kdata } = 9'h5c; end // \


	      9'h15: begin { lk_P0, lk_kdata } = 9'h71; end // q
	      9'h1d: begin { lk_P0, lk_kdata } = 9'h77; end // w
	      9'h24: begin { lk_P0, lk_kdata } = 9'h65; end // e
	      9'h2d: begin { lk_P0, lk_kdata } = 9'h72; end // r
	      9'h2c: begin { lk_P0, lk_kdata } = 9'h74; end // t
	      9'h35: begin { lk_P0, lk_kdata } = 9'h79; end // y
	      9'h3c: begin { lk_P0, lk_kdata } = 9'h75; end // u
	      9'h43: begin { lk_P0, lk_kdata } = 9'h69; end // i
	      9'h44: begin { lk_P0, lk_kdata } = 9'h6f; end // o
	      9'h4d: begin { lk_P0, lk_kdata } = 9'h70; end // p
	      9'h54: begin { lk_P0, lk_kdata } = 9'h40; end // [
	      9'h5b: begin { lk_P0, lk_kdata } = 9'h5b; end // ]

		    9'h1c: begin { lk_P0, lk_kdata } = 9'h61; end // a
	      9'h1b: begin { lk_P0, lk_kdata } = 9'h73; end // s
	      9'h23: begin { lk_P0, lk_kdata } = 9'h64; end // d
	      9'h2b: begin { lk_P0, lk_kdata } = 9'h66; end // f
	      9'h34: begin { lk_P0, lk_kdata } = 9'h67; end // g
	      9'h33: begin { lk_P0, lk_kdata } = 9'h68; end // h
	      9'h3b: begin { lk_P0, lk_kdata } = 9'h6a; end // j
	      9'h42: begin { lk_P0, lk_kdata } = 9'h6b; end // k
	      9'h4b: begin { lk_P0, lk_kdata } = 9'h6c; end // l
	      9'h4c: begin { lk_P0, lk_kdata } = 9'h3b; end // ;
	      9'h52: begin { lk_P0, lk_kdata } = 9'h3a; end // '
	      // $5d, not $5b. This is the ']' key: ctrl gives GS ($1d), GRAPH gives
	      // the ']' semigraphic ($ec) and KANA the closing bracket ($a3), all
	      // at this same scancode. The base table alone said $5b, which is
	      // '[' -- the same character PC ']' ($5b) already produces, so ']'
	      // could not be typed at all and one key was a duplicate.
	      9'h0e: begin { lk_P0, lk_kdata } = 9'h5d; end // `

	      9'h1a: begin { lk_P0, lk_kdata } = 9'h7a; end // z
	      9'h22: begin { lk_P0, lk_kdata } = 9'h78; end // x
	      9'h21: begin { lk_P0, lk_kdata } = 9'h63; end // c
	      9'h2a: begin { lk_P0, lk_kdata } = 9'h76; end // v
		    9'h32: begin { lk_P0, lk_kdata } = 9'h62; end // b
	      9'h31: begin { lk_P0, lk_kdata } = 9'h6e; end // n
	      9'h3a: begin { lk_P0, lk_kdata } = 9'h6d; end // m
	      9'h41: begin { lk_P0, lk_kdata } = 9'h2c; end // ,
	      9'h49: begin { lk_P0, lk_kdata } = 9'h2e; end // .
	      9'h04a: begin { lk_P0, lk_kdata } = 9'h2f; end // / (was '"'; " is shift-2)
	      // The JIS ro key, phy $34: '"' unshifted, '_' shifted, in both XM7
	      // (norm_key_table, VM_keyboard.c.txt) and CSP (standard_key,
	      // keyboard_tables.h:116,221). PC keyboards mostly lack it, so it is
	      // also on ISO's extra key and on End. Main_MiSTer sends a USB JIS ro
	      // key as PS/2 $13 (input.cpp, KEY_RO), not set 2's $51.
	      9'h013: begin { lk_P0, lk_kdata } = 9'h022; end // ro key -> "
	      9'h061: begin { lk_P0, lk_kdata } = 9'h022; end // ro key -> "
	      9'h051: begin { lk_P0, lk_kdata } = 9'h022; end // ro key -> "
	      9'h169: begin { lk_P0, lk_kdata } = 9'h022; end // ro key -> "

	      // Numeric keypad: the same codes as the main-keyboard digits and
	      // punctuation (CSP standard_key, phy $36-$47). Dig Dug reads 8/4/6/2
	      // and cannot tell which of the two keys produced them.
	      9'h14a: begin { lk_P0, lk_kdata } = 9'h2f; end // keypad /
	      9'h07c: begin { lk_P0, lk_kdata } = 9'h2a; end // keypad *
	      9'h079: begin { lk_P0, lk_kdata } = 9'h2b; end // keypad +
	      9'h07b: begin { lk_P0, lk_kdata } = 9'h2d; end // keypad -
	      9'h06c: begin { lk_P0, lk_kdata } = 9'h37; end // keypad 7
	      9'h075: begin { lk_P0, lk_kdata } = 9'h38; end // keypad 8
	      9'h07d: begin { lk_P0, lk_kdata } = 9'h39; end // keypad 9
	      9'h06b: begin { lk_P0, lk_kdata } = 9'h34; end // keypad 4
	      9'h073: begin { lk_P0, lk_kdata } = 9'h35; end // keypad 5
	      9'h074: begin { lk_P0, lk_kdata } = 9'h36; end // keypad 6
	      9'h069: begin { lk_P0, lk_kdata } = 9'h31; end // keypad 1
	      9'h072: begin { lk_P0, lk_kdata } = 9'h32; end // keypad 2
	      9'h07a: begin { lk_P0, lk_kdata } = 9'h33; end // keypad 3
	      9'h070: begin { lk_P0, lk_kdata } = 9'h30; end // keypad 0
	      9'h071: begin { lk_P0, lk_kdata } = 9'h2e; end // keypad .
	      9'h15a: begin { lk_P0, lk_kdata } = 9'h0d; end // keypad enter

	      9'h29: begin { lk_P0, lk_kdata } = 9'h20; end // spacebar
	      9'h5a: begin { lk_P0, lk_kdata } = 9'h0d; end // enter
	      9'h0d: begin { lk_P0, lk_kdata } = 9'h09; end // tab
	      9'h66: begin { lk_P0, lk_kdata } = 9'h08; end // backspace
	      9'h175: begin { lk_P0, lk_kdata } = 9'h1e; end // up
	      9'h174: begin { lk_P0, lk_kdata } = 9'h1c; end // right
	      9'h16b: begin { lk_P0, lk_kdata } = 9'h1d; end // left
	      9'h172: begin { lk_P0, lk_kdata } = 9'h1f; end // down
	      9'h58: begin { lk_P0, lk_kdata } = 9'h00; end // caps lock ?
	      9'h16c: begin { lk_P0, lk_kdata } = 9'h0b; end // home
	      // EL and CLS are $05 and $0C in the character code table (1.9.5 p.1-31), as
	      // the GRAPH and KANA tables above already had. These sent $00.
	      9'h17d: begin { lk_P0, lk_kdata } = 9'h05; end // page up = EL
	      9'h17a: begin { lk_P0, lk_kdata } = 9'h0c; end // page down = CLS
	      9'h170: begin { lk_P0, lk_kdata } = 9'h12; end // insert
	      9'h171: begin { lk_P0, lk_kdata } = 9'h7f; end // delete
	      // 9'h114: BREAKn = ~press_btn; // ctrl right => break
		  endcase
	  end

    // CAP swaps the case of the letters, and only of the letters, in the plain
    // and SHIFT layers: CAP+SHIFT+A is 'a'. XM7 caps_key_table
    // (VM_keyboard.c.txt:353) and CSP (keyboard.cpp:235-245) agree; neither
    // applies it under CTRL, GRAPH or KANA.
    if (caps_h && !ctrl_h && !graph_h && !kana_h && !lk_P0 &&
        (((lk_kdata | 8'h20) >= 8'h61) && ((lk_kdata | 8'h20) <= 8'h7a)))
      lk_kdata = lk_kdata ^ 8'h20;

	end
end

// FM77AV SCAN CODE MODE.
//
// The whole point of it is that it reports key RELEASES, which the FM-7's own
// code system cannot express at all -- the machine can only ever know the last
// key pressed (FM-Techknow 5-1-1, p.113: to stop a character moving you press
// another key). A scan code IS the key's physical number, the same "phy" the
// tables above are transcribed against, with b7 set on the release.
//
// Both references do exactly that and deliver it through the ordinary key
// register and interrupt, so nothing downstream changes: XM7's
// keyboard_to_scan returns the make/break byte unchanged
// (VM_keyboard.c.txt:2106-2126), and 77AVEMU sends AVKeyToScanCode[key] on a
// press and the same value | $80 on a release (fm77avkeyboard.cpp:365,445).
//
// EVERY key reports here, the modifiers included -- the other half of what the
// mode is for, since a title that scans the keyboard needs to see SHIFT itself.
// Their numbers are CTRL $52, SHIFT left/right $53/$54, CAP $55, GRAPH $56,
// KANA $5A and BREAK $5C (77AVEMU fm77avkeyboard.cpp:20-106).
//
// $00 means "this key has no scan code", which is safe because phy numbering
// starts at $01 -- 77AVEMU tests it the same way (`if(0!=AVKeyToScanCode[...])`).
// The FM-7's DUP key and the keypad's '=' and ',' are the gaps:
// no PS/2 key here produces them.
reg [6:0] scan;
always @* begin
  scan = 7'h00;
  case (code)
      9'h076: begin scan = 7'h01; end // ESC
      9'h016: begin scan = 7'h02; end // 1
      9'h01e: begin scan = 7'h03; end // 2
      9'h026: begin scan = 7'h04; end // 3
      9'h025: begin scan = 7'h05; end // 4
      9'h02e: begin scan = 7'h06; end // 5
      9'h036: begin scan = 7'h07; end // 6
      9'h03d: begin scan = 7'h08; end // 7
      9'h03e: begin scan = 7'h09; end // 8
      9'h046: begin scan = 7'h0a; end // 9
      9'h045: begin scan = 7'h0b; end // 0
      9'h04e: begin scan = 7'h0c; end // -
      9'h055: begin scan = 7'h0d; end // ^
      9'h05d: begin scan = 7'h0e; end // YEN
      9'h066: begin scan = 7'h0f; end // BS
      9'h00d: begin scan = 7'h10; end // TAB
      9'h015: begin scan = 7'h11; end // Q
      9'h01d: begin scan = 7'h12; end // W
      9'h024: begin scan = 7'h13; end // E
      9'h02d: begin scan = 7'h14; end // R
      9'h02c: begin scan = 7'h15; end // T
      9'h035: begin scan = 7'h16; end // Y
      9'h03c: begin scan = 7'h17; end // U
      9'h043: begin scan = 7'h18; end // I
      9'h044: begin scan = 7'h19; end // O
      9'h04d: begin scan = 7'h1a; end // P
      9'h054: begin scan = 7'h1b; end // @
      9'h05b: begin scan = 7'h1c; end // [
      9'h05a: begin scan = 7'h1d; end // RET
      9'h01c: begin scan = 7'h1e; end // A
      9'h01b: begin scan = 7'h1f; end // S
      9'h023: begin scan = 7'h20; end // D
      9'h02b: begin scan = 7'h21; end // F
      9'h034: begin scan = 7'h22; end // G
      9'h033: begin scan = 7'h23; end // H
      9'h03b: begin scan = 7'h24; end // J
      9'h042: begin scan = 7'h25; end // K
      9'h04b: begin scan = 7'h26; end // L
      9'h04c: begin scan = 7'h27; end // ;
      9'h052: begin scan = 7'h28; end // :
      9'h00e: begin scan = 7'h29; end // ]
      9'h01a: begin scan = 7'h2a; end // Z
      9'h022: begin scan = 7'h2b; end // X
      9'h021: begin scan = 7'h2c; end // C
      9'h02a: begin scan = 7'h2d; end // V
      9'h032: begin scan = 7'h2e; end // B
      9'h031: begin scan = 7'h2f; end // N
      9'h03a: begin scan = 7'h30; end // M
      9'h041: begin scan = 7'h31; end // ,
      9'h049: begin scan = 7'h32; end // .
      9'h04a: begin scan = 7'h33; end // /
      9'h013: begin scan = 7'h34; end // ro key
      9'h061: begin scan = 7'h34; end // ro key
      9'h051: begin scan = 7'h34; end // ro key
      9'h169: begin scan = 7'h34; end // ro key
      9'h029: begin scan = 7'h35; end // SPACE
      9'h07c: begin scan = 7'h36; end // KP*
      9'h14a: begin scan = 7'h37; end // KP/
      9'h079: begin scan = 7'h38; end // KP+
      9'h07b: begin scan = 7'h39; end // KP-
      9'h06c: begin scan = 7'h3a; end // KP7
      9'h075: begin scan = 7'h3b; end // KP8
      9'h07d: begin scan = 7'h3c; end // KP9
      9'h06b: begin scan = 7'h3e; end // KP4
      9'h073: begin scan = 7'h3f; end // KP5
      9'h074: begin scan = 7'h40; end // KP6
      9'h069: begin scan = 7'h42; end // KP1
      9'h072: begin scan = 7'h43; end // KP2
      9'h07a: begin scan = 7'h44; end // KP3
      9'h15a: begin scan = 7'h45; end // KPRET
      9'h070: begin scan = 7'h46; end // KP0
      9'h071: begin scan = 7'h47; end // KP.
      9'h170: begin scan = 7'h48; end // INS
      9'h17d: begin scan = 7'h49; end // EL=PgUp
      9'h17a: begin scan = 7'h4a; end // CLS=PgDn
      9'h171: begin scan = 7'h4b; end // DEL
      9'h175: begin scan = 7'h4d; end // UP
      9'h16c: begin scan = 7'h4e; end // HOME
      9'h16b: begin scan = 7'h4f; end // LEFT
      9'h172: begin scan = 7'h50; end // DOWN
      9'h174: begin scan = 7'h51; end // RIGHT
      9'h014: begin scan = 7'h52; end // ctrl
      9'h012: begin scan = 7'h53; end // shift left
      9'h059: begin scan = 7'h54; end // shift right
      9'h058: begin scan = 7'h55; end // cap
      9'h011: begin scan = 7'h56; end // graph = alt left
      9'h111: begin scan = 7'h5a; end // kana = alt right
      9'h114: begin scan = 7'h5c; end // break = ctrl right
      9'h005: begin scan = 7'h5d; end // PF1
      9'h006: begin scan = 7'h5e; end // PF2
      9'h004: begin scan = 7'h5f; end // PF3
      9'h00c: begin scan = 7'h60; end // PF4
      9'h003: begin scan = 7'h61; end // PF5
      9'h00b: begin scan = 7'h62; end // PF6
      9'h083: begin scan = 7'h63; end // PF7
      9'h00a: begin scan = 7'h64; end // PF8
      9'h001: begin scan = 7'h65; end // PF9
      9'h009: begin scan = 7'h66; end // PF10
    endcase
end
wire scan_mode = (KEY_CODING == 2'd2);
wire scan_hit  = (scan != 7'h00);
wire scan_pf   = (scan >= 7'h5d);   // PF keys still do not repeat (1.9.4)

always @(posedge CLKSYS) begin
	reg old_state;

	old_state <= ps2_key[10];
	input_strobe <= 1'b0;


	if(old_state != ps2_key[10]) begin
		press_btn <= ps2_key[9];
		code <= ps2_key[8:0];
	  input_strobe <= 1'b1;
	end
end

// $fd02 resets with the keyboard routed to the SUB CPU, not the main one.
//
// m77[0] picks the route: set = main (KEYINn), clear = sub (KSTROBEn). This
// reset value was 3'b111, i.e. keyboard-to-main, and both references say the
// opposite:
//
//   MAME  m_irq_mask = 0x00 at reset (fm7.cpp:1792), and the delivery path is
//         `if(m_irq_mask & IRQ_FLAG_KEY) main_irq_set_flag(...); else
//          m_sub->set_input_line(M6809_FIRQ_LINE, ASSERT_LINE);` (:1120-1126).
//         Mask 0 therefore takes the else branch -> the SUB.
//   CSP   reset() sets `irqmask_keyboard = true` (fm7_mainio.cpp:268), and
//         set_fd02 clears it only when bit 0 is set (:500-503). The same flag
//         drives the sub as SIG_FM7_SUB_KEY_MASK with `firq_mask = !flag`, so
//         the reset state leaves the sub's FIRQ ENABLED.
//
// It would matter for a title that never writes $fd02, since anything that does
// overrides the reset value immediately -- but NO SUCH TITLE HAS BEEN FOUND.
// OS-9 was the candidate and it writes $fd02 twice (frames 147 and 332 at
// bootrom 2, ending $01). So this is a correctness-only fix; see TODO.md.
//
// The sub monitor ROM's input wait at $fd76 is
//
//     $fd76  ORCC  #$40        mask FIRQ
//     $fd78  LDB   <$04        $d004
//     $fd7a  BNE   $fd86
//     $fd7c  BCC   $fd92
//     $fd7e  LDB   <$00        $d000
//     $fd80  BNE   $fd92
//     $fd82  ANDCC #$bf        unmask FIRQ
//     $fd84  BRA   $fd76
//
// which spins until its FIRQ handler puts a byte in $d000/$d004. Route the
// keyboard to the main CPU instead and that byte never arrives, so the sub
// waits forever and the main waits on it -- the BUSY=1/SHALTACn=1 stall in
// P4-16. Only bit 0 is changed here; LPMASKn and TMMASK keep their old reset
// value, since nothing has been measured about those.
wire s0 = ~RESETBn;
always @(posedge CLKSYS) begin
  // 3'b000, not 3'b110: with bits 1 and 2 now read as enables (see the TMMASK
  // and LPMASKn assigns), a reset of 0 leaves the timer and printer sources
  // masked -- which is what CSP resets to (`irqmask_timer = irqmask_printer =
  // true`, fm7_mainio.cpp:266-267). Behaviour at reset is therefore unchanged;
  // only the response to a $fd02 write changes. Bit 0 stays 0, keeping the
  // keyboard routed to the sub, which both references agree on.
  if (s0) m77 <= 3'b000;
  else if (~WFD02n) m77 <= MDATA_in[2:0];
end

// "A code is waiting", driven by a real keystroke rather than by
// `posedge press_btn`.
//
// The edge-triggered version latched on ANY key going down, including the
// modifiers -- so pressing SHIFT presented whatever stale code was still in
// kdata, and the letter that followed produced no new edge at all (press_btn
// was already high), so it was never delivered. Shifted characters therefore
// did nothing. The real MB88401 keyboard MCU sends nothing for a modifier on
// its own.
//
// Setting also wins over clearing, so a keystroke that lands in the same cycle
// the CPU acknowledges the previous one is not silently dropped.
wire is_modifier = (code == 9'h012) || (code == 9'h059) ||  // shift L/R
                   (code == 9'h014) || (code == 9'h114) ||  // ctrl L/R
                   (code == 9'h011) || (code == 9'h111) ||  // alt L/R
                   (code == 9'h058);                        // caps lock
wire is_shift    = (code == 9'h012) || (code == 9'h059);

// Auto-repeat. The keyboard's own MB88401 does this, not the sub CPU, and
// Fujitsu's FM-7 System Specifications (refs/fm7-docs/
// archive-org-fm7-system-specifications, sections 1.9.3-1.9.4, p.1-30) says:
//
//   * Every key except the PF keys repeats: its code again 0.7 s after the
//     press, then every 0.07 s.
//   * With several keys down, the LAST key pressed generates its code until
//     that key is released or the mode changes.
//   * Repeat is cut off when the key is released, when a higher-priority mode
//     is selected, or when SHIFT or CAP changes.
//   * CTRL+SHIFT+0 stops the repeat function and CTRL+SHIFT+1 resumes it.
//
// What the manual leaves open is taken from XM7, the emulator that agrees with
// it (refs/fm7-docs/xm7-retropc/utf8/VM_keyboard.c.txt):
//
//   * A repeat re-sends the code latched at the press; nothing is decoded
//     again (keyboard_event, :2466-2485).
//   * A new key restarts the 0.7 s delay. A PF key, or a key with no code in
//     the current mode, cancels the repeat (keyboard_make, :2701-2723).
//   * ANY modifier press cancels it: modifiers return no code (:2110-2113) and
//     take that same path. XM7 does not cancel on a SHIFT RELEASE; the manual
//     says a change of SHIFT does, and that is followed here.
//   * Only releasing the repeating key stops it, and an older key still held
//     does not take over (keyboard_break, :2815-2818).
//   * FM77AV encoder $04 (00 on, 01 off) and $05 (delay, then interval, in
//     10 ms; a zero in either restores 0.7 s / 0.07 s), :1602-1640, arriving
//     from AVKEYBOARD.v.
//
// CSP is NOT followed here, although it is the primary authority elsewhere: it
// decodes each repeat afresh with the modifiers held at that moment and moves a
// running repeat to a new key without restarting the delay
// (keyboard.cpp:448-457, :504), which the manual contradicts. 77AVEMU repeats
// only in its GUI front end (fssimplewindow_connection.cpp:441-460) -- its
// headless build types ONE character for a key held two seconds. MAME gives the
// same 700 ms / 70 ms "on FM-7" (fm7.cpp:1826-1827) and never implemented it.
//
// Separately, a PC keyboard's own typematic repeats must not reach the machine,
// or a held key would repeat at the PC's rate. Main_MiSTer does not send them to
// this core: user_io_kbd() returns on a repeat (press == 2) unless the core set
// hps_io's PS2WE, and this one does not (user_io.cpp:4070, release 20260912).
// dup_press stays as the guard all the same -- it also keeps a duplicate make
// from toggling KANA. It drops a make for the key that was already the last one
// pressed until some key is released, as CSP's older_vk does (keyboard.cpp:346,
// :252).
reg        key_stb;                // a code is ready in ev_code
reg        ev_rpt;                 // ... and it is an auto-repeat
reg  [8:0] ev_code;                // { $FD00 b7, $FD01 }
reg        rpt_en;                 // CTRL+SHIFT+0/1, encoder $04
reg [11:0] rpt_delay_ms;           // 700, or up to 255 x 10 from encoder $05
reg [11:0] rpt_int_ms;             // 70
reg        rpt_run, rpt_first, rpt_pend;
reg [11:0] rpt_ms;
reg        rpt_P0;
reg  [7:0] rpt_kdata;
reg [15:0] ms_div = 16'd0;
wire       ms_tick     = (ms_div == 16'd47999);      // 1 ms of 48 MHz CLKSYS
wire       rpt_key_on  = shift_h && ctrl_h && ((code == 9'h016) || (code == 9'h069)); // 1
wire       rpt_key_off = shift_h && ctrl_h && ((code == 9'h045) || (code == 9'h070)); // 0
wire       key_press   = input_strobe &  press_btn & ~dup_press;
wire       key_release = input_strobe & ~press_btn;

always @(posedge CLKSYS) begin
  key_stb <= 1'b0;
  ev_rpt  <= 1'b0;
  ms_div  <= ms_tick ? 16'd0 : ms_div + 16'd1;
  if (~RESETBn) begin
    // Back to the power-on value. The manuals do not say, but every reference
    // resets it: XM7's keyboard_reset makes key_fm7 non-zero "for Death Force"
    // (VM_keyboard.c.txt:1444-1446), as do CSP's KEYBOARD::reset()
    // (keyboard.cpp:653) and 77AVEMU's Reset() (fm77avkeyboard.cpp:219). Now that
    // a release no longer clears it, an OSD reset after typing would otherwise
    // leave $FD01 holding the last key -- $0D after RETURN -- for a title that
    // reads it at boot. Bit 8 stays 0 as at power-on; XM7 and CSP set it, 77AVEMU
    // does not.
    last_press_v <= 1'b0;
    rpt_en       <= 1'b1;
    rpt_delay_ms <= 12'd700;
    rpt_int_ms   <= 12'd70;
    rpt_run      <= 1'b0;
    rpt_first    <= 1'b0;
    rpt_pend     <= 1'b0;
    rpt_ms       <= 12'd0;
  end
  else begin
    if (RPT_MODE_STB) begin
      rpt_en <= RPT_MODE_ON;
      if (!RPT_MODE_ON) begin rpt_run <= 1'b0; rpt_pend <= 1'b0; end
    end
    if (RPT_TIME_STB) begin
      if ((RPT_DELAY == 8'd0) || (RPT_INTERVAL == 8'd0)) begin
        rpt_delay_ms <= 12'd700;
        rpt_int_ms   <= 12'd70;
      end
      else begin
        rpt_delay_ms <= {4'd0, RPT_DELAY}    * 12'd10;
        rpt_int_ms   <= {4'd0, RPT_INTERVAL} * 12'd10;
      end
    end

    if (rpt_run && ms_tick) begin
      // >=, not ==. An encoder $05 can shorten the time while a key is held, and a
      // count already past the new value would run on until the 12-bit counter
      // wrapped: up to four seconds with no repeat.
      if (rpt_ms >= (rpt_first ? rpt_delay_ms : rpt_int_ms) - 12'd1) begin
        rpt_ms    <= 12'd0;
        rpt_first <= 1'b0;
        rpt_pend  <= 1'b1;
      end
      else rpt_ms <= rpt_ms + 12'd1;
    end

    if (key_release) begin
      last_press_v <= 1'b0;
      // In scan mode the release is a code of its own. In the FM-7 code system
      // it is nothing at all, and kdata keeps the last code: $FD01 holds. See
      // the declaration of kdata for why.
      if (scan_mode && scan_hit) begin
        ev_code       <= { 1'b0, 1'b1, scan };   // b7 set = break
        key_stb       <= 1'b1;
      end
      if (is_shift || (code == rpt_code)) begin
        rpt_run  <= 1'b0;
        rpt_pend <= 1'b0;
      end
    end
    else if (key_press) begin
      last_press   <= code;
      last_press_v <= 1'b1;
      // Every press ends a running repeat; only a key with a code starts one.
      rpt_run  <= 1'b0;
      rpt_pend <= 1'b0;
      // CTRL+SHIFT+0/1 is a function of the keyboard itself, so it answers in
      // any code system and sends nothing, as XM7 does (keyboard_make,
      // VM_keyboard.c.txt:2627-2640) -- checked before the mode split because
      // in scan mode the key would otherwise report and never reach here.
      if (rpt_key_on)       rpt_en <= 1'b1;
      else if (rpt_key_off) rpt_en <= 1'b0;
      else if (scan_mode) begin
        if (scan_hit) begin
          ev_code               <= { 1'b0, 1'b0, scan };
          key_stb               <= 1'b1;
          rpt_code              <= code;
          { rpt_P0, rpt_kdata } <= { 1'b0, 1'b0, scan };
          rpt_run               <= rpt_en & ~scan_pf;
          rpt_first             <= 1'b1;
          rpt_ms                <= 12'd0;
        end
      end
      else if (is_modifier) ;
      else if (lk_hit) begin
        ev_code               <= { lk_P0, lk_kdata };
        key_stb               <= 1'b1;
        rpt_code              <= code;
        { rpt_P0, rpt_kdata } <= { lk_P0, lk_kdata };
        rpt_run               <= rpt_en & ~lk_P0;    // PF keys never repeat
        rpt_first             <= 1'b1;
        rpt_ms                <= 12'd0;
      end
    end
    else if (rpt_pend) begin
      rpt_pend      <= 1'b0;
      ev_code       <= { rpt_P0, rpt_kdata };
      key_stb       <= 1'b1;
      ev_rpt        <= 1'b1;
    end
  end
end

// One main-CPU or sub-CPU read produces two decode strobes: a Q-phase pulse
// followed by the E-phase pulse where the 6809 actually latches the data. The
// old level clear acknowledged either keyboard read during the Q pulse. That
// made the interrupt disappear before the read had completed and, more
// importantly, made this read-clear side effect depend on the wrong half of
// the bus cycle. Remember which pulse is the E-phase one and clear at its
// close, matching CLKCTRL.v/TIMER.v's $fd03/$fd04 acknowledge idiom.
reg rfd01_d, kack_d, rfd01_ephase, kack_ephase;
always @(posedge CLKSYS) begin
  rfd01_d <= RFD01n;
  kack_d <= KACKNGn;
  if (rfd01_d & ~RFD01n) rfd01_ephase <= EB;
  if (kack_d & ~KACKNGn) kack_ephase <= SEB;
end

// Delivery: ev_code into $FD01 and the strobe, through a queue in scan mode.
//
// A code that arrives while the last one is still unread used to overwrite it.
// In the FM77AV scan-code mode that loses BREAKS, and a lost break is a key the
// title believes is held until it is pressed again. "Joypad keys" made it
// common: a d-pad turn is a break and a make 1 ms apart (JOYKEYS.v), and
// Kugyokuden's d-pad stuck in the old direction now and then (Danjuro,
// 2026-11-26, on hardware). Both references queue here: 77AVEMU pushes onto
// keyCodeQueue whenever the key IRQ is still set (fm77avkeyboard.cpp:357-369)
// and pops the next code on the read that acknowledges (ProcessKeyCodeInQueue,
// called from fm77avio.cpp:657,742); CSP's key_fifo is 512 deep
// (keyboard.cpp:1197).
//
// Scan mode only. The FM-7 code system sends no releases, so nothing it drops
// can stick, and its overwrite is what every title tested so far ran against;
// both references queue there too, but no title has shown a need. An
// auto-repeat is dropped rather than queued while anything is waiting -- it is
// the same code again, and stacking them behind a slow reader would replay a
// held key after it was let go. A full queue drops the new code.
localparam KQ_DEPTH = 16;
reg  [8:0] kq [0:KQ_DEPTH-1];
reg  [3:0] kq_rd, kq_wr;
reg  [4:0] kq_n;
wire       kbd_ack = (~rfd01_d & RFD01n & rfd01_ephase) ||
                     (~kack_d & KACKNGn & kack_ephase);
wire       kq_busy = (m132 & ~kbd_ack) | (kq_n != 5'd0);
always @(posedge CLKSYS) begin
  if (~RESETBn || ~scan_mode) begin
    kq_rd <= 4'd0; kq_wr <= 4'd0; kq_n <= 5'd0;
  end
  if (~RESETBn) begin
    // Back to the power-on value; see the repeat block for why.
    { P0, kdata } <= 9'h0ff;
    m132 <= 1'b0;
  end
  else if (scan_mode) begin
    // Oldest first: the head goes out on the acknowledge, ev_code joins the tail.
    if (kbd_ack && kq_n != 5'd0) begin
      { P0, kdata } <= kq[kq_rd];
      kq_rd <= kq_rd + 4'd1;
    end
    else if (kbd_ack && !key_stb) m132 <= 1'b0;
    if (key_stb && !kq_busy) begin
      { P0, kdata } <= ev_code;
      m132 <= 1'b1;
    end
    else if (key_stb && !ev_rpt && kq_n != KQ_DEPTH) begin
      kq[kq_wr] <= ev_code;
      kq_wr <= kq_wr + 4'd1;
    end
`ifdef VERILATOR
    if (key_stb && kq_busy)
      $display("KQ %s %03x behind %03x, %0d waiting",
               (ev_rpt || kq_n == KQ_DEPTH) ? "drop" : "queue", ev_code, {P0, kdata}, kq_n);
`endif
    kq_n <= kq_n + ((key_stb && kq_busy && !ev_rpt && kq_n != KQ_DEPTH) ? 5'd1 : 5'd0)
                 - ((kbd_ack && kq_n != 5'd0) ? 5'd1 : 5'd0);
  end
  else begin
    // FM-7 code system: the newest code wins. Setting wins over clearing.
    if (key_stb) begin
      { P0, kdata } <= ev_code;
      m132 <= 1'b1;
    end
    else if (kbd_ack) m132 <= 1'b0;
  end
end

assign KSTROBEn = ~(m132 & ~m77[0]);
assign KEYINn = ~(m132 & m77[0]);
// $fd02's bits are interrupt ENABLES, not masks -- a set bit turns the source
// ON. Both references agree, despite MAME naming its variable `irq_mask`:
//
//   MAME fm7.cpp:1098   if(m_irq_mask & IRQ_FLAG_TIMER) main_irq_set_flag(...)
//   CSP  fm7_mainio.cpp:482
//                       if((val & 0x04) != 0) irqmask_timer = false;   // enabled
//
// Bit 0 was already written that way here -- `KEYINn = ~(m132 & m77[0])` asserts
// the main's keyboard IRQ when bit 0 is SET. Bits 1 and 2 were the other way
// round, so the same write meant "enable" on one bit and "disable" on the next
// two.
//
// The consumers both treat their input as active-high-masks:
//   CLKCTRL.v:107   if (_2MS_tick) m50_1 <= TMMASK;   m50_1=1 -> IRQn deasserted
//   PERIPHERAL.v:127                LPINTn <= LPMASKn; LPINTn=1 -> no IRQ
// so enabling on a set bit means inverting here.
//
// Measured: Ys writes $fd02 <- $05 at pc=$116f, immediately ahead of its ISR at
// $117d -- bit 0 (keyboard) plus bit 2 (timer). With bit 2 read as a mask its
// timer IRQ never fired, the ISR ran exactly once, and $11e2 (`STA $ffe5`) never
// executed at all, so the flag its main loop polls at $1113 stayed $00 forever.
// See P4-8.
assign LPMASKn = ~m77[1];
assign TMMASK = ~m77[2];

endmodule
