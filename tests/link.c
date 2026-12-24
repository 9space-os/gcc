/*
 * ld through the driver: with -DLIB an object for an archive without a symbol
 * index (ar rcS: ld makes the index itself) or for a partial link (gcc -r,
 * without plan9.ld); without it the program that uses it
 */
#include <stdio.h>
#ifdef LIB
int linkdata = 40;
int linkadd(int n) { return linkdata + n; }
#else
extern int linkdata;
extern int linkadd(int);

int
main(void)
{
	if(linkadd(2) != 42 || linkdata != 40){
		printf("link: FAIL %d\n", linkadd(2));
		return 1;
	}
	return 0;
}
#endif
