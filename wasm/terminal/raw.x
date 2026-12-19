// Standard terminal I/O. The same program also runs in a native terminal.
#include <poll.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

int main(void) {
  struct termios saved;
  if (tcgetattr(STDIN_FILENO, &saved)) return 1;
  struct termios raw = saved;
  cfmakeraw(&raw);
  if (tcsetattr(STDIN_FILENO, TCSANOW, &raw)) return 1;
  printf("\033[?1049h\033[?25l\033[2J");

  int x = 10, y = 5, tick = 0;
  struct pollfd input = { STDIN_FILENO, POLLIN, 0 };
  while (1) {
    struct winsize size;
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &size)) break;
    if (x > size.ws_col) x = size.ws_col;
    if (y > size.ws_row) y = size.ws_row;
    printf("\033[H\033[2K%d x %d  %c  WASD moves, Q quits",
           size.ws_col, size.ws_row, "|/-\\"[tick++ % 4]);
    printf("\033[%d;%dH\033[92m@\033[0m", y, x);
    fflush(stdout);

    int ready = poll(&input, 1, 120);
    if (ready < 0) break;
    if (!ready) continue;
    char key;
    if (read(STDIN_FILENO, &key, 1) != 1 || key == 'q' || key == 'Q') break;
    printf("\033[%d;%dH ", y, x);
    if (key == 'w' && y > 2) y--;
    if (key == 's' && y < size.ws_row) y++;
    if (key == 'a' && x > 1) x--;
    if (key == 'd' && x < size.ws_col) x++;
  }

  printf("\033[?25h\033[?1049l");
  tcsetattr(STDIN_FILENO, TCSANOW, &saved);
  puts("Raw mode ended.");
  return 0;
}
