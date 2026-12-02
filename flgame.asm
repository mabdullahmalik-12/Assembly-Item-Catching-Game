[org 0x0100]
jmp start

start:
    call install_int08

    call clrscr
    call startScreen

wait_start:
    mov ah, 0x00
    int 0x16
    cmp al, 0x0D                ; Enter -> start game
    je play_again
    cmp al, 0x1B                ; ESC -> exit
    je exit_program
    jmp wait_start

play_again:
    call run_game

    ; copy current score into endScreen's final_value
    call sync_final_score
    call endScreen

wait_end:
    mov ah, 0x00
    int 0x16
    cmp al, 0x0D                ; Enter -> play again
    je play_again
    cmp al, 0x1B                ; ESC -> exit
    je exit_program
    jmp wait_end

exit_program:
    call uninstall_int08
    call clrscr
    mov ax, 0x4C00
    int 0x21

%include "flstart.asm"
%include "flclr.asm"
%include "flplay.asm"
%include "flend.asm"