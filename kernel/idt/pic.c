#include "pic.h"

void pic_remap() {
    // ICW1 - start initialization
    outb(0x20, 0x11);   // master PIC
    outb(0xA0, 0x11);   // slave PIC

    // ICW2 - remap vectors
    outb(0x21, 0x20);   // master starts at 0x20
    outb(0xA1, 0x28);   // slave starts at 0x28

    // ICW3 - cascading
    outb(0x21, 0x04);
    outb(0xA1, 0x02);

    // ICW4 - 8086 mode
    outb(0x21, 0x01);
    outb(0xA1, 0x01);

    // unmask all interrupts
    outb(0x21, 0x00);
    outb(0xA1, 0x00);
}
