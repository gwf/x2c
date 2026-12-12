/* One SHA-256 block on the processor's SHA instructions. digest.x owns the
   portable rounds and runs them when this returns zero. */
#include <stddef.h>
#include <stdint.h>

#if defined(__aarch64__) && (defined(__APPLE__) || defined(__linux__))
#include <arm_neon.h>
#ifdef __linux__
#include <sys/auxv.h>
#endif

/* Every Apple arm64 processor has these instructions. */
static int supported(void) {
#ifdef __linux__
  return (getauxval(AT_HWCAP) & HWCAP_SHA2) != 0;
#else
  return 1;
#endif
}

/* Assembly, because clang 15 hides the intrinsics unless the whole file
   targets a processor that has them. */
#define SHA(name, operands) ".arch_extension sha2\n\t" name " " operands

static inline uint32x4_t
sha256h(uint32x4_t abcd, uint32x4_t efgh, uint32x4_t wk) {
  __asm__(SHA("sha256h", "%q0, %q1, %2.4s")
          : "+w"(abcd) : "w"(efgh), "w"(wk));
  return abcd;
}

static inline uint32x4_t
sha256h2(uint32x4_t efgh, uint32x4_t abcd, uint32x4_t wk) {
  __asm__(SHA("sha256h2", "%q0, %q1, %2.4s")
          : "+w"(efgh) : "w"(abcd), "w"(wk));
  return efgh;
}

/* The four message words after w0 to w3. */
static inline uint32x4_t
schedule(uint32x4_t w0, uint32x4_t w1, uint32x4_t w2, uint32x4_t w3) {
  __asm__(SHA("sha256su0", "%0.4s, %1.4s") : "+w"(w0) : "w"(w1));
  __asm__(SHA("sha256su1", "%0.4s, %1.4s, %2.4s")
          : "+w"(w0) : "w"(w2), "w"(w3));
  return w0;
}

static inline uint32x4_t load(const unsigned char *bytes) {
  return vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(bytes)));
}

static void
compress(uint32_t *state, const unsigned char *block, const uint32_t *round) {
  uint32x4_t abcd = vld1q_u32(state), efgh = vld1q_u32(state + 4);
  uint32x4_t a = abcd, e = efgh;
  uint32x4_t w0 = load(block), w1 = load(block + 16);
  uint32x4_t w2 = load(block + 32), w3 = load(block + 48);
  for (int i = 0; i < 64; i += 4) {
    uint32x4_t wk = vaddq_u32(w0, vld1q_u32(round + i)), before = a;
    uint32x4_t next = schedule(w0, w1, w2, w3);
    a = sha256h(a, e, wk);
    e = sha256h2(e, before, wk);
    w0 = w1; w1 = w2; w2 = w3; w3 = next;
  }
  vst1q_u32(state, vaddq_u32(abcd, a));
  vst1q_u32(state + 4, vaddq_u32(efgh, e));
}

#elif defined(__x86_64__)
#include <cpuid.h>
#include <immintrin.h>

/* CPUID is slow under a hypervisor, so its answer is kept: 1 for absent,
   2 for present. Racing threads store the same answer. */
static int supported(void) {
  static _Atomic int known;
  int answer = known;
  if (!answer) {
    unsigned a, b = 0, c, d;
    answer = __get_cpuid_count(7, 0, &a, &b, &c, &d) && (b >> 29 & 1) ? 2 : 1;
    known = answer;
  }
  return answer == 2;
}

__attribute__((target("sha,sse4.1"))) static inline __m128i
load(const unsigned char *bytes) {
  const __m128i swap = _mm_set_epi8(
    12, 13, 14, 15, 8, 9, 10, 11, 4, 5, 6, 7, 0, 1, 2, 3);
  return _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *) bytes), swap);
}

/* The instructions hold the state as the words ABEF and CDGH, high to low. */
__attribute__((target("sha,sse4.1"))) static void
compress(uint32_t *state, const unsigned char *block, const uint32_t *round) {
  __m128i *words = (__m128i *) state;
  __m128i cdab = _mm_shuffle_epi32(_mm_loadu_si128(words), 0xB1);
  __m128i efgh = _mm_shuffle_epi32(_mm_loadu_si128(words + 1), 0x1B);
  __m128i abef = _mm_alignr_epi8(cdab, efgh, 8);
  __m128i cdgh = _mm_blend_epi16(efgh, cdab, 0xF0);
  __m128i a = abef, c = cdgh;
  __m128i w0 = load(block), w1 = load(block + 16);
  __m128i w2 = load(block + 32), w3 = load(block + 48);
  for (int i = 0; i < 64; i += 4) {
    __m128i k = _mm_loadu_si128((const __m128i *) (round + i));
    __m128i wk = _mm_add_epi32(w0, k);
    __m128i next = _mm_add_epi32(
      _mm_sha256msg1_epu32(w0, w1), _mm_alignr_epi8(w3, w2, 4));
    next = _mm_sha256msg2_epu32(next, w3);
    c = _mm_sha256rnds2_epu32(c, a, wk);
    a = _mm_sha256rnds2_epu32(a, c, _mm_shuffle_epi32(wk, 0x0E));
    w0 = w1; w1 = w2; w2 = w3; w3 = next;
  }
  __m128i feba = _mm_shuffle_epi32(_mm_add_epi32(abef, a), 0x1B);
  __m128i dchg = _mm_shuffle_epi32(_mm_add_epi32(cdgh, c), 0xB1);
  _mm_storeu_si128(words, _mm_blend_epi16(feba, dchg, 0xF0));
  _mm_storeu_si128(words + 1, _mm_alignr_epi8(dchg, feba, 8));
}

#else
static int supported(void) { return 0; }

static void
compress(uint32_t *state, const unsigned char *block, const uint32_t *round) {
  (void) state; (void) block; (void) round;
}
#endif

/* Compresses the 64 bytes at `block` into `state` with the 64 constants of
   `round`, and returns nonzero. Returns zero and changes nothing when the
   processor lacks the instructions. */
int x2c_sha256_block(
  uint32_t *state, const unsigned char *block, const uint32_t *round) {
  if (!supported()) return 0;
  compress(state, block, round);
  return 1;
}
