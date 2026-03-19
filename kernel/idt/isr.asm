[BITS 32]

; tell NASM these C functions exist
extern isr0_handler
extern isr13_handler
extern isr14_handler
extern irq0_handler
extern irq1_handler

; make our stubs visible to C files
global isr0
global isr13
global isr14
global irq0
global irq1

; ── CPU EXCEPTION STUBS ──────────────────────────────────────────────
; CPU fires these automatically when something goes wrong
; pusha = push all registers (save state before C touches them)
; popa  = pop all registers  (restore state after C is done)
; iret  = return from interrupt (not normal ret)
;         restores EFLAGS, CS, EIP that CPU pushed automatically

isr0:
    pusha               ; save all registers
    call isr0_handler   ; call C handler
    popa                ; restore all registers
    iret                ; return from interrupt

isr13:
    pusha
    call isr13_handler  ; general protection fault
    popa
    add esp, 4 
    iret

isr14:
    pusha
    call isr14_handler  ; page fault
    popa
    add esp, 4
    iret

; ── HARDWARE INTERRUPT STUBS ─────────────────────────────────────────
; these come from PIC chip (keyboard, timer etc)
; must send EOI (End Of Interrupt) to PIC after handling
; otherwise PIC thinks interrupt is still being handled
; and never sends another interrupt

irq0:
    pusha
    call irq0_handler   ; timer
    mov al, 0x20        ; EOI command
    out 0x20, al        ; send to PIC - "im done handling this"
    popa
    iret

irq1:
    pusha
    call irq1_handler   ; keyboard
    mov al, 0x20        ; EOI command
    out 0x20, al        ; send to PIC
    popa
    iret

global irq_default
irq_default:
    pusha
    mov al, 0x20
    out 0x20, al    ; EOI to master PIC
    out 0xA0, al    ; EOI to slave PIC
    popa
    iret
