section .data
    ; Format strings for printf
    hex_format: db "%02hhx", 0
    newline: db 10, 0

    ; Default test data (Part 1/2)
    x_struct: dd 5
    x_num: db 0xaa, 1, 2, 0x44, 0x4f

    y_struct: dd 6
    y_num: db 0xaa, 1, 2, 3, 0x44, 0x4f

    ; PRNG variables (Part 3)
    STATE: dw 0xACE1          ; seed - must not be 0
    MASK: dw 0xB400           ; taps at bits 16,14,13,11

section .bss
    input_buffer: resb 608    ; buffer for fgets (600 + extra)

section .text
    global main
    extern printf
    extern puts
    extern fgets
    extern stdin
    extern malloc
    extern strlen

;---------------------------------------------------------------
; print_multi - prints multi-precision integer in hex
; Input: pointer to struct multi on stack
;---------------------------------------------------------------
print_multi:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    mov esi, [ebp+8]          ; esi = pointer to struct
    mov ecx, [esi]            ; ecx = size
    lea edi, [esi + 4]        ; edi = pointer to num array

    ; Start from last byte (big endian output)
    mov ebx, ecx
    dec ebx                   ; ebx = size - 1 (index of last byte)

.print_loop:
    cmp ebx, 0
    jl .print_done

    movzx eax, byte [edi + ebx]
    push eax
    push hex_format
    call printf
    add esp, 8

    dec ebx
    jmp .print_loop

.print_done:
    push newline
    call printf
    add esp, 4

    pop edi
    pop esi
    pop ebx
    pop ebp
    ret

;---------------------------------------------------------------
; getmulti - reads hex string from stdin, returns struct multi*
; Returns: pointer to allocated struct in eax
;---------------------------------------------------------------
getmulti:
    push ebp
    mov ebp, esp
    sub esp, 4                ; [ebp-4] = string length
    push ebx
    push esi
    push edi

    ; Read line from stdin
    push dword [stdin]
    push 600
    push input_buffer
    call fgets
    add esp, 12

    ; Get string length
    push input_buffer
    call strlen
    add esp, 4
    mov ecx, eax              ; ecx = length

    ; Remove trailing newline if present
    cmp ecx, 0
    je .empty_input
    mov al, [input_buffer + ecx - 1]
    cmp al, 10
    jne .no_newline
    dec ecx
    mov byte [input_buffer + ecx], 0
.no_newline:

    ; Save string length before malloc (malloc destroys ecx)
    mov [ebp-4], ecx

    ; Calculate number of bytes needed: (len + 1) / 2
    mov eax, ecx
    inc eax
    shr eax, 1                ; eax = num_bytes
    mov edi, eax              ; edi = num_bytes

    ; Allocate struct: 4 bytes for size + num_bytes
    lea eax, [edi + 4]
    push eax
    call malloc
    add esp, 4
    mov esi, eax              ; esi = pointer to struct

    ; Store size
    mov [esi], edi

    ; Convert hex string to bytes (right to left)
    ; Restore string length, edi = num_bytes
    mov ecx, [ebp-4]
    lea ebx, [input_buffer + ecx]  ; ebx points past end of string
    xor edx, edx              ; edx = byte index in num array

.convert_loop:
    cmp edx, edi
    jge .convert_done

    ; Get low nibble (rightmost char)
    dec ebx
    cmp ebx, input_buffer
    jl .pad_zero_low
    movzx eax, byte [ebx]
    call hex_to_val
    jmp .got_low
.pad_zero_low:
    xor eax, eax
.got_low:
    mov cl, al                ; cl = low nibble

    ; Get high nibble
    dec ebx
    cmp ebx, input_buffer
    jl .pad_zero_high
    movzx eax, byte [ebx]
    call hex_to_val
    jmp .got_high
.pad_zero_high:
    xor eax, eax
.got_high:
    shl al, 4
    or al, cl                 ; al = full byte

    ; Store in num array
    mov [esi + 4 + edx], al
    inc edx
    jmp .convert_loop

.convert_done:
.empty_input:
    mov eax, esi              ; return pointer

    pop edi
    pop esi
    pop ebx
    add esp, 4                ; clean up local variable
    pop ebp
    ret

;---------------------------------------------------------------
; hex_to_val - converts hex char in al to value
; Input: eax = hex character
; Output: eax = value (0-15)
;---------------------------------------------------------------
hex_to_val:
    cmp al, '9'
    jle .is_digit
    cmp al, 'F'
    jle .is_upper
    ; lowercase a-f
    sub al, 'a'
    add al, 10
    ret
.is_upper:
    sub al, 'A'
    add al, 10
    ret
.is_digit:
    sub al, '0'
    ret

;---------------------------------------------------------------
; MaxMin - get max and min pointers by size
; Input: eax = ptr1, ebx = ptr2
; Output: eax = larger, ebx = smaller (by size field)
; NOT C calling convention!
;---------------------------------------------------------------
MaxMin:
    mov ecx, [eax]            ; ecx = size1
    cmp ecx, [ebx]            ; compare with size2
    jge .maxmin_done
    xchg eax, ebx             ; swap if size1 < size2
.maxmin_done:
    ret

;---------------------------------------------------------------
; add_multi - adds two multi-precision integers
; Input: two pointers to struct multi on stack
; Output: pointer to result struct in eax
;---------------------------------------------------------------
add_multi:
    push ebp
    mov ebp, esp
    sub esp, 16               ; [ebp-4]=result, [ebp-8]=max_len, [ebp-12]=min_len, [ebp-16]=carry
    push ebx
    push esi
    push edi

    ; Get max and min pointers
    mov eax, [ebp+8]          ; first arg
    mov ebx, [ebp+12]         ; second arg
    call MaxMin
    ; eax = larger, ebx = smaller

    mov esi, eax              ; esi = larger
    mov edi, ebx              ; edi = smaller

    mov eax, [esi]            ; max_len
    mov [ebp-8], eax
    mov eax, [edi]            ; min_len
    mov [ebp-12], eax

    ; Allocate result: 4 + max_len + 1
    mov eax, [ebp-8]
    add eax, 5
    push eax
    call malloc
    add esp, 4
    mov [ebp-4], eax          ; save result pointer

    ; Set result size = max_len + 1
    mov ecx, [ebp-8]
    inc ecx
    mov [eax], ecx

    ; Setup for addition
    mov ebx, eax              ; ebx = result pointer
    xor ecx, ecx              ; ecx = index
    mov byte [ebp-16], 0      ; carry = 0

.add_loop1:
    ; Phase 1: add both arrays (0 to min_len-1)
    cmp ecx, [ebp-12]         ; compare index with min_len
    jge .add_loop2

    ; Restore carry flag using bt (bit test sets CF from bit 0)
    bt dword [ebp-16], 0
    mov al, [esi + 4 + ecx]   ; byte from larger
    adc al, [edi + 4 + ecx]   ; add byte from smaller with carry
    setc byte [ebp-16]        ; save new carry
    mov [ebx + 4 + ecx], al   ; store result

    inc ecx
    jmp .add_loop1

.add_loop2:
    ; Phase 2: propagate carry through larger (min_len to max_len-1)
    cmp ecx, [ebp-8]          ; compare index with max_len
    jge .add_final

    bt dword [ebp-16], 0      ; restore carry
    mov al, [esi + 4 + ecx]
    adc al, 0                 ; add just carry
    setc byte [ebp-16]        ; save carry
    mov [ebx + 4 + ecx], al

    inc ecx
    jmp .add_loop2

.add_final:
    ; Phase 3: store final carry
    mov al, [ebp-16]
    mov [ebx + 4 + ecx], al

    mov eax, [ebp-4]          ; return result pointer

    pop edi
    pop esi
    pop ebx
    add esp, 16
    pop ebp
    ret

;---------------------------------------------------------------
; rand_num - LFSR pseudo-random number generator
; Output: ax = 16-bit random number
; Note: only uses caller-saved registers (ax, cx, dx)
;---------------------------------------------------------------
rand_num:
    mov ax, [STATE]
    mov dx, ax
    and dx, [MASK]

    ; Compute parity by XORing bytes
    xor dh, dl
    ; Now parity flag reflects parity of masked bits

    ; Save parity result BEFORE shr (which destroys PF)
    setpo cl                  ; cl = 1 if parity odd, 0 if even

    shr ax, 1                 ; shift right (destroys PF)

    test cl, cl               ; check saved parity
    jz .parity_even           ; if cl=0 (even), don't set MSB
    or ax, 0x8000             ; set MSB if parity was odd
.parity_even:
    mov [STATE], ax
    ret

;---------------------------------------------------------------
; PRmulti - generate random multi-precision integer
; Output: pointer to struct in eax
;---------------------------------------------------------------
PRmulti:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    ; Get random length (1-255)
.get_length:
    call rand_num
    and eax, 0xFF             ; use low 8 bits
    test eax, eax
    jz .get_length            ; retry if zero
    mov edi, eax              ; edi = length

    ; Allocate struct
    lea eax, [edi + 4]
    push eax
    call malloc
    add esp, 4
    mov esi, eax              ; esi = struct pointer

    ; Store size
    mov [esi], edi

    ; Fill with random bytes
    xor ebx, ebx              ; index = 0
.fill_loop:
    cmp ebx, edi
    jge .fill_done

    call rand_num
    mov [esi + 4 + ebx], al   ; store low byte

    inc ebx
    jmp .fill_loop

.fill_done:
    mov eax, esi              ; return pointer

    pop edi
    pop esi
    pop ebx
    pop ebp
    ret

;---------------------------------------------------------------
; main - entry point
;---------------------------------------------------------------
main:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    mov eax, [ebp+8]          ; argc
    cmp eax, 1
    je .default_mode          ; no args

    ; Check argv[1]
    mov eax, [ebp+12]         ; argv
    mov eax, [eax+4]          ; argv[1]
    movzx ebx, byte [eax+1]   ; second char ('-X' -> 'X')

    cmp bl, 'I'
    je .input_mode

    cmp bl, 'R'
    je .random_mode

.default_mode:
    mov esi, x_struct
    mov edi, y_struct
    jmp .process

.input_mode:
    call getmulti
    mov esi, eax
    call getmulti
    mov edi, eax
    jmp .process

.random_mode:
    call PRmulti
    mov esi, eax
    call PRmulti
    mov edi, eax

.process:
    ; Print first number
    push esi
    call print_multi
    add esp, 4

    ; Print second number
    push edi
    call print_multi
    add esp, 4

    ; Add numbers
    push edi
    push esi
    call add_multi
    add esp, 8

    ; Print result
    push eax
    call print_multi
    add esp, 4

    ; Exit
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    mov esp, ebp
    pop ebp
    ret
