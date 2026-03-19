all: run

boot.bin: boot/boot.asm
	nasm -f bin boot/boot.asm -o boot.bin

kernel.o: kernel/kernel.c
	gcc -m32 -ffreestanding -nostdlib -fno-stack-protector -fno-pic -fno-asynchronous-unwind-tables -c kernel/kernel.c -o kernel.o

idt.o: kernel/idt/idt.c
	gcc -m32 -ffreestanding -nostdlib -fno-stack-protector -fno-pic -fno-asynchronous-unwind-tables -c kernel/idt/idt.c -o idt.o

isr.o: kernel/idt/isr.asm
	nasm -f elf32 kernel/idt/isr.asm -o isr.o
entry.o: kernel/entry.asm
	nasm -f elf32 kernel/entry.asm -o entry.o
kernel.bin: entry.o kernel.o idt.o isr.o pic.o
	ld -m elf_i386 -T kernel/linker.ld -o kernel.bin --oformat binary entry.o kernel.o idt.o isr.o pic.o

os.img: boot.bin kernel.bin
	dd if=/dev/zero of=os.img bs=512 count=2880
	dd if=boot.bin of=os.img conv=notrunc
	dd if=kernel.bin of=os.img seek=1 conv=notrunc

run: os.img
	qemu-system-i386 -drive format=raw,file=os.img,index=0,media=disk -boot c

clean:
	rm -f *.o *.bin *.img
pic.o: kernel/idt/pic.c
	gcc -m32 -ffreestanding -nostdlib -fno-stack-protector -fno-pic -fno-asynchronous-unwind-tables -c kernel/idt/pic.c -o pic.o
