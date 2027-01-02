/* MSVC x86 TLS pointer offset inside TEB (fs:[0x2C]). */
.globl __tls_array
.set __tls_array, 0x2C

.text
/* MSVC x86 __chkstk: probes stack pages and adjusts %esp down by %eax. */
.globl __chkstk
__chkstk:
    push %ecx
    lea 4(%esp), %ecx
    sub %eax, %ecx
    sbb %eax, %eax
    not %eax
    and %eax, %ecx
    mov %esp, %eax
    and $0xFFFFF000, %eax
1:
    cmp %eax, %ecx
    jb 2f
    mov %ecx, %eax
    pop %ecx
    xchg %eax, %esp
    mov (%eax), %eax
    mov %eax, (%esp)
    ret
2:
    sub $0x1000, %eax
    test %eax, (%eax)
    jmp 1b

/* MSVC x86 __aulldiv (stdcall, callee cleans 16 bytes) -> libgcc ___udivdi3. */
.globl __aulldiv
__aulldiv:
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    call ___udivdi3
    add $16, %esp
    ret $16

/* MSVC x86 __aullrem (stdcall, callee cleans 16 bytes) -> libgcc ___umoddi3. */
.globl __aullrem
__aullrem:
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    call ___umoddi3
    add $16, %esp
    ret $16

/* MSVC x86 __alldiv (stdcall, callee cleans 16 bytes) -> libgcc ___divdi3. */
.globl __alldiv
__alldiv:
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    call ___divdi3
    add $16, %esp
    ret $16

/* MSVC x86 __allrem (stdcall, callee cleans 16 bytes) -> libgcc ___moddi3. */
.globl __allrem
__allrem:
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    push 16(%esp)
    call ___moddi3
    add $16, %esp
    ret $16
