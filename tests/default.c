/* what <stdlib.h> and <math.h> give without a feature macro on other systems:
   alloca (_DEFAULT_SOURCE from the driver), M_PI */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int
main(void)
{
	char *p = alloca(16);

	strcpy(p, "default");
	printf("%s %.4f\n", p, M_PI);
	return 0;
}
