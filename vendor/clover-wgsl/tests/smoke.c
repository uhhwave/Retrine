// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#include "clover_wgsl.h"
#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #expr); return EXIT_FAILURE; } } while (0)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    CHECK(argc == 3);
    FILE *f = fopen(argv[1], "rb");
    CHECK(f);
    CHECK(fseek(f, 0, SEEK_END) == 0);
    long length = ftell(f);
    CHECK(length >= 0);
    rewind(f);
    char *source = malloc((size_t)length + 1);
    CHECK(source);
    CHECK(fread(source, 1, (size_t)length, f) == (size_t)length);
    source[length] = 0;
    fclose(f);
    char *error = NULL;
    char *msl = clover_msl(source, &error);
    if (!msl) fprintf(stderr, "%s\n", error ? error : "no diagnostic");
    CHECK(msl && !error);
    CHECK(strstr(msl, "cloverVertex("));
    CHECK(strstr(msl, "cloverFragment("));
    CHECK(strstr(msl, "cloverStateFragment("));
    f = fopen(argv[2], "wb");
    CHECK(f);
    CHECK(fwrite(msl, 1, strlen(msl), f) == strlen(msl));
    fclose(f);
    clover_free(msl);
    free(source);
    CHECK(!clover_msl("invalid WGSL", &error));
    CHECK(error);
    clover_free(error);
    clover_free(NULL);
    puts("C ABI smoke passed");
    return 0;
}
