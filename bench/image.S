.section .rodata.fpga,"a"
.global image,image_end
image:
.incbin "p11_fp16.bin"
image_end:
