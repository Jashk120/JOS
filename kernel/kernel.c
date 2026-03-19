#include "idt/idt.h"
#include "idt/pic.h"
extern void shell_prompt();

__attribute__((section(".text.start")))
void kernel_main() {
    unsigned char* vga = (unsigned char*)0xB8000;

    for (int i = 0; i < 80 * 25 * 2; i += 2) {
        vga[i]     = ' ';
        vga[i + 1] = 0x0F;
    }

    char* msg = "Kernel loaded - IDT initializing...";
    for (int i = 0; msg[i] != '\0'; i++) {
        vga[i * 2]     = msg[i];
        vga[i * 2 + 1] = 0x0F;
    }

    pic_remap();
    idt_init();

    while (inb(0x64) & 0x01)
        inb(0x60);

    sti();
    shell_prompt();

    char* msg2 = "IDT loaded! Type below:";
    for (int i = 0; msg2[i] != '\0'; i++) {
        vga[160 + i * 2]     = msg2[i];
        vga[160 + i * 2 + 1] = 0x0A;
    }

    while(1);
}
