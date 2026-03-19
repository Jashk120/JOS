#include "idt.h"
#include "pic.h"

extern void isr0();
extern void isr13();
extern void isr14();
extern void irq0();
extern void irq1();
extern void irq_default();

// ── IDT ──────────────────────────────────────────────────────────────
struct idt_entry idt[256];
struct idt_desc  idtr;

void idt_set_gate(uint8_t num, uint32_t handler) {
    idt[num].offset_low  = handler & 0xFFFF;
    idt[num].selector    = 0x08;
    idt[num].zero        = 0;
    idt[num].type_attr   = 0x8E;
    idt[num].offset_high = (handler >> 16) & 0xFFFF;
}

void idt_init() {
    idtr.limit = (sizeof(struct idt_entry) * 256) - 1;
    idtr.base  = (uint32_t)idt;
    for (int i = 0; i < 256; i++)
        idt_set_gate(i, (uint32_t)irq_default);
    idt_set_gate(0x00, (uint32_t)isr0);
    idt_set_gate(0x0D, (uint32_t)isr13);
    idt_set_gate(0x0E, (uint32_t)isr14);
    idt_set_gate(0x20, (uint32_t)irq0);
    idt_set_gate(0x21, (uint32_t)irq1);
    asm volatile("lidt %0" : : "m"(idtr) : "memory");
}

// ── EXCEPTIONS ───────────────────────────────────────────────────────
void isr0_handler() {
    unsigned char* vga = (unsigned char*)0xB8000;
    char* msg = "EXCEPTION: Divide by zero";
    for (int i = 0; msg[i]; i++) { vga[i*2]=msg[i]; vga[i*2+1]=0x4F; }
    while(1);
}
void isr13_handler() {
    unsigned char* vga = (unsigned char*)0xB8000;
    char* msg = "EXCEPTION: General Protection Fault";
    for (int i = 0; msg[i]; i++) { vga[i*2]=msg[i]; vga[i*2+1]=0x4F; }
    while(1);
}
void isr14_handler() {
    unsigned char* vga = (unsigned char*)0xB8000;
    char* msg = "EXCEPTION: Page Fault";
    for (int i = 0; msg[i]; i++) { vga[i*2]=msg[i]; vga[i*2+1]=0x4F; }
    while(1);
}

// ── TTY STATE ────────────────────────────────────────────────────────
#define VGA_WIDTH  80
#define VGA_HEIGHT 25
#define VGA_BASE   ((unsigned char*)0xB8000)
#define CMD_SIZE   80
#define HIST_SIZE  10

int term_col = 0;
int term_row = 0;

char cmd_buf[CMD_SIZE];
int  cmd_len    = 0;
int  cmd_cursor = 0;

char history[HIST_SIZE][CMD_SIZE];
int  hist_count = 0;
int  hist_index = -1;
char saved_line[CMD_SIZE];
int  saved_len  = 0;

int prompt_row = 0;
int extended   = 0;

// ── HARDWARE CURSOR ──────────────────────────────────────────────────
void cursor_set(int row, int col) {
    unsigned short pos = row * 80 + col;
    outb(0x3D4, 0x0F);
    outb(0x3D5, (unsigned char)(pos & 0xFF));
    outb(0x3D4, 0x0E);
    outb(0x3D5, (unsigned char)(pos >> 8));
}

// ── TERMINAL ─────────────────────────────────────────────────────────
void term_putchar(char c) {
    unsigned char* vga = VGA_BASE;
    if (c == '\n') {
        term_col = 0;
        term_row++;
    } else if (c == '\b') {
        if (term_col > 0) {
            term_col--;
            vga[(term_row * 80 + term_col) * 2]     = ' ';
            vga[(term_row * 80 + term_col) * 2 + 1] = 0x0F;
        }
    } else {
        vga[(term_row * 80 + term_col) * 2]     = c;
        vga[(term_row * 80 + term_col) * 2 + 1] = 0x0F;
        term_col++;
        if (term_col >= VGA_WIDTH) { term_col = 0; term_row++; }
    }
    if (term_row >= VGA_HEIGHT) {
        for (int r = 1; r < VGA_HEIGHT; r++)
            for (int c = 0; c < VGA_WIDTH; c++) {
                vga[(r-1)*80*2+c*2]   = vga[r*80*2+c*2];
                vga[(r-1)*80*2+c*2+1] = vga[r*80*2+c*2+1];
            }
        for (int c = 0; c < VGA_WIDTH; c++) {
            vga[(VGA_HEIGHT-1)*80*2+c*2]   = ' ';
            vga[(VGA_HEIGHT-1)*80*2+c*2+1] = 0x0F;
        }
        term_row = VGA_HEIGHT - 1;
        if (prompt_row > 0) prompt_row--;
    }
    cursor_set(term_row, term_col);
}

void term_print(char* s) {
    for (int i = 0; s[i]; i++) term_putchar(s[i]);
}

// ── LINE REDRAW ──────────────────────────────────────────────────────
void redraw_line() {
    unsigned char* vga = VGA_BASE;
    for (int i = 0; i < cmd_len; i++) {
        int pos = (prompt_row * 80 + 2 + i) * 2;
        vga[pos]   = cmd_buf[i];
        vga[pos+1] = 0x0F;
    }
    for (int i = cmd_len; i < CMD_SIZE; i++) {
        int pos = (prompt_row * 80 + 2 + i) * 2;
        vga[pos]   = ' ';
        vga[pos+1] = 0x0F;
    }
    cursor_set(prompt_row, 2 + cmd_cursor);
}

// ── SHELL ────────────────────────────────────────────────────────────
int kstrcmp(const char* a, const char* b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a - *b;
}

void shell_run(char* cmd) {
    if (kstrcmp(cmd, "help") == 0) {
        term_print("\ncommands: help, clear, hello, version\n");
    } else if (kstrcmp(cmd, "clear") == 0) {
        unsigned char* vga = VGA_BASE;
        for (int i = 0; i < VGA_WIDTH * VGA_HEIGHT * 2; i += 2)
            { vga[i] = ' '; vga[i+1] = 0x0F; }
        term_row = 0; term_col = 0;
    } else if (kstrcmp(cmd, "hello") == 0) {
        term_print("\nhello from your OS!\n");
    } else if (kstrcmp(cmd, "version") == 0) {
        term_print("\nmyOS v0.1 - built from scratch\n");
    } else if (cmd[0] != '\0') {
        term_print("\nunknown command. type help\n");
    }
}

void shell_prompt() {
    term_putchar('\n');
    prompt_row = term_row;
    term_putchar('>');
    term_putchar(' ');
}

// ── KEYBOARD ─────────────────────────────────────────────────────────
unsigned char kbdus[58] = {
    0, 27, '1','2','3','4','5','6','7','8','9','0','-','=','\b',
    '\t','q','w','e','r','t','y','u','i','o','p','[',']','\n',
    0,'a','s','d','f','g','h','j','k','l',';','\'','`',
    0,'\\','z','x','c','v','b','n','m',',','.','/',0,'*',0,' '
};

void irq0_handler() {}

void irq1_handler() {
   
    if (sc == 0xE0) { 
    extended = 1; 
    // debug: show E at top right so we know 0xE0 arrived
    unsigned char* vga = VGA_BASE;
    vga[158] = 'E';
    vga[159] = 0x4F;
    return; 
    }
    
    unsigned char sc = inb(0x60);
    if (sc & 0x80) { extended = 0; return; }
    if (sc == 0xE0) { extended = 1; return; }

    if (extended) {
        extended = 0;
        switch(sc) {
            case 0x4B: // left
                if (cmd_cursor > 0) { cmd_cursor--; cursor_set(prompt_row, 2+cmd_cursor); }
                break;
            case 0x4D: // right
                if (cmd_cursor < cmd_len) { cmd_cursor++; cursor_set(prompt_row, 2+cmd_cursor); }
                break;
            case 0x48: // up
                if (hist_index == -1 && hist_count > 0) {
                    for (int i=0;i<cmd_len;i++) saved_line[i]=cmd_buf[i];
                    saved_len = cmd_len;
                }
                if (hist_index < hist_count-1) {
                    hist_index++;
                    int idx = (hist_count-1-hist_index) % HIST_SIZE;
                    int i = 0;
                    while (history[idx][i]) { cmd_buf[i]=history[idx][i]; i++; }
                    cmd_len=i; cmd_cursor=i;
                    redraw_line();
                }
                break;
            case 0x50: // down
                if (hist_index > 0) {
                    hist_index--;
                    int idx = (hist_count-1-hist_index) % HIST_SIZE;
                    int i = 0;
                    while (history[idx][i]) { cmd_buf[i]=history[idx][i]; i++; }
                    cmd_len=i; cmd_cursor=i;
                    redraw_line();
                } else if (hist_index == 0) {
                    hist_index = -1;
                    for (int i=0;i<saved_len;i++) cmd_buf[i]=saved_line[i];
                    cmd_len=saved_len; cmd_cursor=saved_len;
                    redraw_line();
                }
                break;
            case 0x47: // home
                cmd_cursor=0; cursor_set(prompt_row,2); break;
            case 0x4F: // end
                cmd_cursor=cmd_len; cursor_set(prompt_row,2+cmd_len); break;
            case 0x53: // delete
                if (cmd_cursor < cmd_len) {
                    for (int i=cmd_cursor;i<cmd_len-1;i++) cmd_buf[i]=cmd_buf[i+1];
                    cmd_len--; redraw_line();
                }
                break;
        }
        return;
    }

    if (sc >= 58) return;
    char ascii = kbdus[sc];
    if (ascii == 0) return;

    if (ascii == '\n') {
        cmd_buf[cmd_len] = '\0';
        if (cmd_len > 0) {
            int idx = hist_count % HIST_SIZE;
            for (int i=0;i<=cmd_len;i++) history[idx][i]=cmd_buf[i];
            hist_count++;
        }
        term_putchar('\n');
        shell_run(cmd_buf);
        cmd_len=0; cmd_cursor=0; hist_index=-1;
        shell_prompt();

    } else if (ascii == '\b') {
        if (cmd_cursor > 0) {
            for (int i=cmd_cursor-1;i<cmd_len-1;i++) cmd_buf[i]=cmd_buf[i+1];
            cmd_len--; cmd_cursor--;
            redraw_line();
        }

    } else {
        if (cmd_len < CMD_SIZE-1) {
            for (int i=cmd_len;i>cmd_cursor;i--) cmd_buf[i]=cmd_buf[i-1];
            cmd_buf[cmd_cursor]=ascii;
            cmd_len++; cmd_cursor++;
            redraw_line();
        }
    }
}
