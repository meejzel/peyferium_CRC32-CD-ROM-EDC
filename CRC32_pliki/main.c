#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

#define SYSFS_DIR   "/sys/kernel/sykt_crc32sys"
#define PATH_IN     SYSFS_DIR "/dsejmi"
#define PATH_CTRL   SYSFS_DIR "/dtejmi"
#define PATH_STATE  SYSFS_DIR "/dcejmi"
#define PATH_RESULT SYSFS_DIR "/drejmi"

#define STATE_DONE_MASK  0x8  // bit 3 = done_flag

// Funkcja do zapisu 8-bitowego bajtu do dsejmi 
static int write_byte(uint8_t byte) {
    FILE *f = fopen(PATH_IN, "w");
    if (!f) {
        perror("fopen(dsejmi)");
        return -1;
    }
    // Zapis w formacie hex
    fprintf(f, "0x%02x\n", byte);
    fclose(f);
    return 0;
}

// Funkcja do zapisu 32-bitowego słowa do dtejmi (CTRL_ADDR)
static int write_ctrl(uint32_t cmd) {
    FILE *f = fopen(PATH_CTRL, "w");
    if (!f) {
        perror("fopen(dtejmi)");
        return -1;
    }
    // Zapis w formacie hex
    fprintf(f, "0x%08x\n", cmd);
    fclose(f);
    return 0;
}

// Funkcja do odczytu 32-bitowego stanu z dcejmi (STATE_ADDR)
static int read_state(uint32_t *state) {
    FILE *f = fopen(PATH_STATE, "r");
    if (!f) {
        perror("fopen(dcejmi)");
        return -1;
    }
    // Odczyt hex
    if (fscanf(f, "0x%x", state) != 1) {
        fclose(f);
        fprintf(stderr, "Failed to parse state\n");
        return -1;
    }
    fclose(f);
    return 0;
}

// Funkcja do odczytu 32-bitowego wyniku z drejmi (RESULT_ADDR)
static int read_result(uint32_t *crc) {
    FILE *f = fopen(PATH_RESULT, "r");
    if (!f) {
        perror("fopen(drejmi)");
        return -1;
    }
    // Odczyt hex
    if (fscanf(f, "0x%x", crc) != 1) {
        fclose(f);
        fprintf(stderr, "Failed to parse result\n");
        return -1;
    }
    fclose(f);
    return 0;
}

// Czeka, aż done_flag - bit 3 stanie się 1.
// Zwraca 0 jeśli DONE albo -1 jeśli timeout lub błąd.
static int wait_for_done(int timeout_ms) {
    const int poll_interval_us = 1000; // 1 ms
    int elapsed = 0;
    uint32_t state;
    while (elapsed < timeout_ms) {
        if (read_state(&state) < 0) {
            return -1;
        }
        if (state & STATE_DONE_MASK) {
            return 0;
        }
        usleep(poll_interval_us);
        elapsed++;
    }
    return -1; // timeout
}

// TEST 1: CRC(123456789), 0x6EC2EDC4
static int test1(void) {
    printf("TEST 1: \"123456789\"\n");
    // Wpisz bajty ASCII '1'..'9'
    const char *s = "123456789";
    for (int i = 0; i < 9; i++) {
        if (write_byte((uint8_t)s[i]) < 0) return -1;
    }
    // START (bit 2 = 1 → cmd=0x4)
    if (write_ctrl(0x4) < 0) return -1;
    // czekamy max 100 ms
    if (wait_for_done(100) < 0) {
        fprintf(stderr, "Timeout waiting for DONE in TEST 1\n");
        return -1;
    }
    // odczyt rezultatu
    uint32_t crc;
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0x6EC2EDC4)\n\n", crc);
    return (crc == 0x6EC2EDC4) ? 0 : -1;
}

// TEST 2: CLR + "XYZ", 0x01093BD9
static int test2(void) {
    printf("TEST 2: CLR + \"XYZ\"\n");
    // CLR (bit 0=1 i cmd=0x1)
    if (write_ctrl(0x1) < 0) return -1;
    // Po kolei 'X','Y','Z'
    const char *s = "XYZ";
    for (int i = 0; i < 3; i++) {
        if (write_byte((uint8_t)s[i]) < 0) return -1;
    }
    // Start
    if (write_ctrl(0x4) < 0) return -1;
    if (wait_for_done(100) < 0) {
        fprintf(stderr, "Timeout waiting for DONE in TEST 2\n");
        return -1;
    }
    uint32_t crc;
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0x01093BD9)\n\n", crc);
    return (crc == 0x01093BD9) ? 0 : -1;
}

// TEST 3: overflow 251 bajtów, 0xD365D7A3
static int test3(void) {
    printf("TEST 3: overflow 251 bajtów\n");
    // CLR
    if (write_ctrl(0x1) < 0) return -1;
    // Zapis 251 bajtów: 0x00....0xF9 + 0xFA, ten ostatni odrzucony
    for (int i = 0; i < 251; i++) {
        if (write_byte((uint8_t)(i & 0xFF)) < 0) return -1;
    }
    // Start
    if (write_ctrl(0x4) < 0) return -1;
    if (wait_for_done(3000) < 0) {
        fprintf(stderr, "Timeout waiting for DONE in TEST 3\n");
        return -1;
    }
    uint32_t crc;
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0xD365D7A3)\n\n", crc);
    return (crc == 0xD365D7A3) ? 0 : -1;
}

// TEST 4a: "123", 0x913B39A3
// TEST 4b: CLR + "123456789", 0x6EC2EDC4
static int test4(void) {
    printf("TEST 4a: \"123\"\n");
    // CLR
    if (write_ctrl(0x1) < 0) return -1;
    // Wpisz '1','2','3'
    const char *s1 = "123";
    for (int i = 0; i < 3; i++) {
        if (write_byte((uint8_t)s1[i]) < 0) return -1;
    }
    // Start
    if (write_ctrl(0x4) < 0) return -1;
    if (wait_for_done(50) < 0) {
        fprintf(stderr, "Timeout waiting for DONE w TEST 4a\n");
        return -1;
    }
    uint32_t crc1;
    if (read_result(&crc1) < 0) return -1;
    printf("  CRC(\"123\") = 0x%08x  (EXP = 0x913B39A3)\n", crc1);
    if (crc1 != 0x913B39A3) return -1;

    printf("TEST 4b: CLR + \"123456789\"\n");
    // CLR ponownie
    if (write_ctrl(0x1) < 0) return -1;
    // Wpisywanie '1'..'9'
    const char *s2 = "123456789";
    for (int i = 0; i < 9; i++) {
        if (write_byte((uint8_t)s2[i]) < 0) return -1;
    }
    // Start
    if (write_ctrl(0x4) < 0) return -1;
    if (wait_for_done(100) < 0) {
        fprintf(stderr, "Timeout waiting for DONE w TEST 4b\n");
        return -1;
    }
    uint32_t crc2;
    if (read_result(&crc2) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0x6EC2EDC4)\n\n", crc2);
    return (crc2 == 0x6EC2EDC4) ? 0 : -1;
}

// TEST 5: busy-write podczas liczenia (20 bajtów 0x00..0x13), 0xEEF8DDF7
static int test5(void) {
    printf("TEST 5: busy-write podczas liczenia\n");
    // CLR
    if (write_ctrl(0x1) < 0) return -1;
    // Zapis 20 bajtów 0x00..0x13
    for (int i = 0; i < 20; i++) {
        if (write_byte((uint8_t)i) < 0) return -1;
    }
    // Start
    if (write_ctrl(0x4) < 0) return -1;
    // Od razu próbuje zapisać 0xFF (ma być zignorowane)
    if (write_byte(0xFF) < 0) return -1;
    if (wait_for_done(100) < 0) {
        fprintf(stderr, "Timeout waiting for DONE w TEST 5\n");
        return -1;
    }
    uint32_t crc;
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0xEEF8DDF7)\n\n", crc);
    return (crc == 0xEEF8DDF7) ? 0 : -1;
}

// TEST 6: pusty bufor, 0x00000000
static int test6(void) {
    printf("TEST 6: pusty bufor\n");
    if (write_ctrl(0x1) < 0) return -1;      // CLR
    if (write_ctrl(0x4) < 0) return -1;      // START (ignored)
    usleep(10000);                           // poczekaj 10 ms
    uint32_t state, crc;
    if (read_state(&state) < 0) return -1;
    if ((state & STATE_DONE_MASK) != 0) {
        fprintf(stderr, "ERROR: DONE powinien być 0 w TEST 6\n");
        return -1;
    }
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0x00000000)\n\n", crc);
    return (crc == 0x00000000) ? 0 : -1;
}

// TEST 7: wrap-around, 0x642D3D4D
static int test7(void) {
    printf("TEST 7: wrap-around nadpisanie\n");
    // CLR
    if (write_ctrl(0x1) < 0) return -1;
    // Zapis 4 bajtów 0xAA,0xBB,0xCC,0xDD
    uint8_t seq1[4] = { 0xAA, 0xBB, 0xCC, 0xDD };
    for (int i = 0; i < 4; i++) {
        if (write_byte(seq1[i]) < 0) return -1;
    }
    // SETPTR0 (bit 1=1 → cmd=0x2)
    if (write_ctrl(0x2) < 0) return -1;
    // Nadpisujemy dwa bajty 0x11, 0x22
    if (write_byte(0x11) < 0) return -1;
    if (write_byte(0x22) < 0) return -1;
    // START
    if (write_ctrl(0x4) < 0) return -1;
    if (wait_for_done(50) < 0) {
        fprintf(stderr, "Timeout waiting for DONE w TEST 7\n");
        return -1;
    }
    uint32_t crc;
    if (read_result(&crc) < 0) return -1;
    printf("  CRC = 0x%08x  (EXP = 0x642D3D4D)\n\n", crc);
    return (crc == 0x642D3D4D) ? 0 : -1;
}

int main(void) {
    int failures = 0;

    if (test1()   < 0) failures++;
    if (test2()   < 0) failures++;
    if (test3()   < 0) failures++;
    if (test4()   < 0) failures++;
    if (test5()   < 0) failures++;
    if (test6()   < 0) failures++;
    if (test7()   < 0) failures++;

    if (failures == 0) {
        printf("Wszystkie testy zaliczone.\n");
        return EXIT_SUCCESS;
    } else {
        printf("Niepowodzeń: %d test(y).\n", failures);
        return EXIT_FAILURE;
    }
}
