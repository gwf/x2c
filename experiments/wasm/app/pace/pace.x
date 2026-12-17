// Round to the nearest second. The slider covers 180 to 600 seconds per km.
int finish_seconds(int pace, int meters) => (pace * meters + 500) / 1000;
