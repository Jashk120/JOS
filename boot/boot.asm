[BITS 16]       ; tell NASM to generate 16-bit instructions
                ; CPU boots in Real Mode = 16-bit, acting like 8086
                ; if we dont say this NASM assumes 32-bit = wrong bytes = crash
[ORG 0x7C00]    ; tell NASM our code lives at address 0x7C00 in RAM
                ; BIOS always loads bootloader here, hardcoded since 1981
                ; without this all our address calculations would be wrong
start:
    jmp 0x0000:real_start   ; far jump to force CS=0x0000, flush pipeline
real_start:
    ; ── ZERO SEGMENTS ────────────────────────────────────────────────
    ; BIOS ran before us and left registers in unknown state
    ; we dont trust BIOS, we set everything ourselves
    ; ES:BX is where BIOS puts disk data, ES could be garbage from BIOS
    ; physical address = ES x 16 + BX, wrong ES = kernel loads to wrong place
    mov ax, 0
    mov ds, ax      ; DS = data segment, zero it, dont trust BIOS
    mov es, ax      ; ES = extra segment, BIOS disk read uses ES:BX
    mov ss, ax      ; SS = stack segment, zero it too
    mov sp, 0x7C00  ; stack pointer just below our bootloader
                    ; stack grows downward so it wont overwrite us

    ; ── LOAD KERNEL FROM DISK ────────────────────────────────────────
    ; BIOS provides int 0x13 = disk service (training wheels, only works in Real Mode)
    ; after we switch to Protected Mode BIOS is dead, cant use this anymore
    ; so we load kernel NOW before switching modes
    ; each register below is BIOS defined - wrong register = wrong result
    mov ah, 0x02    ; ah = which BIOS disk function to use
                    ; 0x02 = read sectors, only means read for int 0x13
                    ; if int was 0x10 (video) then 0x02 means something else entirely
                    ; BIOS defines what each value means per interrupt
    mov al, 20      ; al = how many sectors to read
                    ; each sector = 512 bytes, so 5 x 512 = 2560 bytes max kernel size
                    ; kernel is ~200 bytes right now so 5 is plenty
    mov ch, 0       ; ch = cylinder number (which ring/track on disk)
                    ; cylinder 0 = outermost track, thats where we are
                    ; BIOS defined, must use ch
    mov cl, 2       ; cl = sector number (which slice of the track)
                    ; sector 1 = us (bootloader), sector 2 = kernel starts here
                    ; BIOS defined, must use cl
    mov dh, 0       ; dh = head number (which side of disk platter)
                    ; head 0 = top side of first platter
                    ; BIOS defined, must use dh
    mov dl, 0x80    ; dl = drive number
                    ; 0x80 = first hard disk (BIOS numbering)
                    ; 0x00 = floppy, 0x80 = HDD, BIOS defined
    mov bx, 0x1000  ; bx = destination address in RAM to load kernel into
                    ; BIOS defined that address goes in BX
                    ; 0x1000 is OUR choice, safe empty RAM area
                    ; combined with ES=0: physical = 0x0000 x 16 + 0x1000 = 0x1000
    int 0x13        ; knock on BIOS door - hey do the disk read!
                    ; CPU looks up interrupt 0x13 in BIOS interrupt table
                    ; BIOS reads sectors from disk into RAM at ES:BX = 0x1000
    jc disk_error   ; jc = jump if carry flag = 1
                    ; BIOS sets carry flag to 1 if something went wrong
                    ; carry flag = 0 means success, carry flag = 1 means error
                    ; if error jump to disk_error label and show E on screen

    ; ── SWITCH TO PROTECTED MODE ─────────────────────────────────────
    cli             ; disable maskable hardware interrupts
                    ; keyboard, timer, disk interrupts = all silenced
                    ; if interrupt fires mid-switch CPU uses wrong interrupt table
                    ; NMI (serious hardware errors) still fires, we cant stop those
                    ; cli = just dont interrupt me im busy switching modes

    lgdt [gdt_desc] ; load GDT - tell CPU where our rulebook lives in RAM
                    ; gdt_desc is a 6 byte structure at bottom of this file
                    ; 2 bytes = size of GDT, 4 bytes = address of GDT
                    ; CPU stores this in hidden register GDTR
                    ; from now on every memory access checks GDT first

    mov eax, cr0    ; CR0 = control register, holds CPU mode flags
                    ; cant modify CR0 directly, Intel wont allow it
                    ; must copy it out first, modify copy, write back
                    ; eax is our scratchpad
    or eax, 1       ; bit 0 of CR0 = PE = Protection Enable
                    ; 1 in binary = 0000...0001 = only flips bit 0
                    ; OR logic: existing bits untouched, bit 0 forced to 1
                    ; using OR not MOV because MOV would wipe all other CR0 flags
    mov cr0, eax    ; write modified value back to CR0
                    ; THIS IS THE MOMENT - CPU is now in Protected Mode
                    ; but pipeline still has 16-bit instructions queued up

    jmp 0x08:pm_entry   ; far jump - two things at once:
                        ; 1. flushes CPU pipeline (drops queued 16-bit instructions)
                        ; 2. sets CS = 0x08 (points to kernel code GDT entry)
                        ; 0x08 = byte offset 8 in GDT = entry 1 = kernel code rules
                        ; pm_entry = label where 32-bit code starts
                        ; cant just do jmp pm_entry (near jump wont update CS)

; ── DISK ERROR HANDLER ───────────────────────────────────────────────
disk_error:
    mov ah, 0x0E    ; ah = 0x0E for int 0x10 = teletype print character
                    ; same register ah but different interrupt = different meaning
                    ; for int 0x13 ah=0x02 meant read disk
                    ; for int 0x10 ah=0x0E means print character
    mov al, 'E'     ; al = character to print = E for Error
                    ; if you see E on screen disk read failed
    int 0x10        ; BIOS video service - print the character
    jmp $           ; $ = current address = infinite loop
                    ; hang here forever, nothing else to do

; ── PROTECTED MODE ENTRY ─────────────────────────────────────────────
[BITS 32]           ; tell NASM generate 32-bit instructions from here
                    ; CPU is now in Protected Mode, 32-bit instructions only
                    ; EAX not AX, ESP not SP, full 32-bit registers
pm_entry:
    mov ax, 0x10    ; 0x10 = byte offset 16 in GDT = entry 2 = kernel data rules
                    ; segment registers now point to GDT entries not raw addresses
                    ; CS was set by far jump to 0x08 (code), now we set data segments
    mov ds, ax      ; DS = data segment, reads/writes go through GDT entry 2
    mov es, ax      ; ES = extra segment, same rules
    mov ss, ax      ; SS = stack segment, same rules
                    ; cant mov directly into segment registers, must go through ax
    mov esp, 0x9F000 ; set up kernel stack at safe empty RAM address
                     ; stack grows downward from here
                     ; without this any function call = instant crash
    jmp 0x1000      ; jump to kernel! we loaded it here with int 0x13
                    ; CPU starts executing kernel_main() from this address
                    ; bootloader job done, kernel takes over from here

hang:
    jmp hang        ; should never reach here
                    ; if kernel returns (it wont) loop forever

; ── GDT - GLOBAL DESCRIPTOR TABLE ────────────────────────────────────
; permission rulebook - CPU checks this before every memory access
; 3 entries x 8 bytes each = 24 bytes total
; CS/DS/SS are now indexes into this table not raw addresses
gdt_start:

gdt_null:           ; entry 0 - byte offset 0x00
    dq 0            ; Intel requires first entry to be all zeros
                    ; no reason given, just do it or CPU throws exception
                    ; dq = define quad = 8 bytes of zeros

gdt_code:           ; entry 1 - byte offset 0x08, CS points here
    dw 0xFFFF       ; limit bits 0-15, lower 16 bits of segment size
    dw 0x0000       ; base bits 0-15, segment starts at address 0
    db 0x00         ; base bits 16-23, still 0, segment starts at 0
    db 10011010b    ; access byte - the permission slip
                    ; bit 7 = 1 = present, this entry is valid
                    ; bit 6-5 = 00 = ring 0 = kernel god mode
                    ; bit 4 = 1 = code or data descriptor
                    ; bit 3 = 1 = this is CODE (executable)
                    ; bit 2 = 0 = ring 0 only, no lower rings
                    ; bit 1 = 1 = readable
                    ; bit 0 = 0 = not accessed yet, CPU sets this later
    db 11001111b    ; flags + limit bits 16-19
                    ; bit 7 = 1 = granularity, limit x 4096 = 4GB coverage
                    ; bit 6 = 1 = 32-bit segment
                    ; bit 5 = 0 = not 64-bit (we switch to long mode later)
                    ; bit 4 = 0 = AVL, unused, ignore
                    ; bits 3-0 = 1111 = upper 4 bits of limit = 0xFFFFF total
    db 0x00         ; base bits 24-31, still 0, flat memory model

gdt_data:           ; entry 2 - byte offset 0x10, DS/ES/SS point here
    dw 0xFFFF       ; same limit as code, covers full 4GB
    dw 0x0000       ; base = 0, starts at beginning of RAM
    db 0x00         ; base middle byte
    db 10010010b    ; access byte - different from code
                    ; bit 7 = 1 = present
                    ; bit 6-5 = 00 = ring 0
                    ; bit 4 = 1 = code or data descriptor
                    ; bit 3 = 0 = DATA (not executable, security!)
                    ; bit 2 = 0 = grows upward
                    ; bit 1 = 1 = writable (can write variables here)
                    ; bit 0 = 0 = not accessed yet
    db 11001111b    ; same flags as code segment
    db 0x00         ; base high byte

gdt_end:            ; label marking end of GDT, used to calculate size below

; ── GDT DESCRIPTOR ───────────────────────────────────────────────────
gdt_desc:           ; 6 byte structure that lgdt reads
                    ; like a table of contents pointing to the actual GDT
    dw gdt_end - gdt_start - 1  ; size of GDT in bytes minus 1
                                 ; Intel spec says store as actual_size - 1
                                 ; NASM calculates this automatically at assembly time
    dd gdt_start                 ; physical address of GDT in RAM
                                 ; CPU goes here to find the rulebook

; ── BOOT SIGNATURE ───────────────────────────────────────────────────
times 510-($-$$) db 0   ; pad with zeros until byte 510
                         ; $ = current position, $$ = start (0x7C00)
                         ; $-$$ = how many bytes written so far
                         ; 510 - that = how many zeros to add
                         ; makes sure magic number lands at bytes 511-512
dw 0xAA55               ; magic bootable signature - last 2 bytes of sector
                         ; BIOS checks these 2 bytes after reading sector
                         ; 0xAA55 = yes this is bootable, jump to 0x7C00
                         ; anything else = not bootable, skip this disk
                         ; stored as 55 AA in memory (little endian, LSB first)
