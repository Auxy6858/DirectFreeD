.globl _fltused
.data
_fltused:
    .long 0x9875

.text
/* MSVC x64 __chkstk: probes stack pages for allocation size in %rax
 * without modifying %rsp, %rax, or any argument registers. */
.globl __chkstk
__chkstk:
    sub $0x10, %rsp
    mov %r10, (%rsp)
    mov %r11, 8(%rsp)
    xor %r11, %r11
    lea 0x18(%rsp), %r10
    sub %rax, %r10
    cmovb %r11, %r10
    mov %gs:0x10, %r11
    cmp %r11, %r10
    jae 2f
    and $0xFFFFFFFFFFFFF000, %r10
1:
    lea -0x1000(%r11), %r11
    test %r10, (%r11)
    cmp %r11, %r10
    jne 1b
2:
    mov (%rsp), %r10
    mov 8(%rsp), %r11
    add $0x10, %rsp
    ret
