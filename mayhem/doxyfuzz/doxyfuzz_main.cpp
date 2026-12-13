// doxyfuzz: doxygen's own main(), driven by a fixed per-target Doxyfile and one fuzzed input file.
//
//   doxyfuzz <name> <input>       run doxygen with mayhem/doxyfuzz/<name>.cfg on <input>
//   doxyfuzz -x_noenv <file> ...  anything starting with '-' is passed to doxygen unchanged
//
// doxygen picks its parser from the input's file extension, but Mayhem hands the target an input
// file of arbitrary name (bare @@). So the wrapper makes a private scratch directory under $TMPDIR
// (default /tmp; the image itself is read-only while Mayhem fuzzes), copies the input there as
// input.<ext>, and runs doxygen with the target's Doxyfile. The cwd is left alone: every path doxygen
// needs is absolute, and the process ends where Mayhem started it. That
// Doxyfile names the copy as $(DOXYFUZZ_INPUT), its directory as $(DOXYFUZZ_INPUT_DIR), the output
// directory as $(DOXYFUZZ_OUT) and the config dir as $(DOXYFUZZ_CFG_DIR). The scratch directory is
// removed when the process exits normally (also through doxygen's own exit() calls) and when a
// sanitizer report ends it (the sanitizer death callback). A kill from outside (a timeout) skips it.
// doxygen keeps process-global state and runs once per process, so this is a file-input target:
// one input per process, nothing carried over.
//
// Parser targets stop after parsing. doxygen's main() is initDoxygen, readConfiguration,
// checkConfiguration, adjustConfiguration, parseInput, generateOutput. Every input parser (language
// scanners, preprocessor, comment scanner, markdown, tag files, layout file) runs in parseInput; only
// the doc-comment parser (docparser) and mscgen run from generateOutput. So the targets whose code
// under test is in parseInput call the first five steps themselves and exit, instead of also running
// the output generators. That keeps each run's footprint to the parser, so Mayhem can tell inputs
// apart. dox (doc parser) and msc (mscgen) run doxygen's whole main().
// doxygen's main() is renamed to doxygen_original_main (llvm-objcopy --redefine-sym in build.sh).
#define _XOPEN_SOURCE 700
#include <ftw.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <string>

#ifndef DOXYFUZZ_CFG_DIR
#define DOXYFUZZ_CFG_DIR "/mayhem/mayhem/doxyfuzz"
#endif

extern "C" int doxygen_original_main(int argc, char **argv);
// doxygen's pipeline steps (src/doxygen.h).
void initDoxygen();
void readConfiguration(int argc, char **argv);
void checkConfiguration();
void adjustConfiguration();
void parseInput();
// From the sanitizer runtime (ASan/UBSan); weak, so a build without sanitizers still links.
extern "C" void __sanitizer_set_death_callback(void (*callback)(void)) __attribute__((weak));

static std::string g_scratch;

static int rmEntry(const char *path, const struct stat *, int, struct FTW *)
{
  remove(path);
  return 0;
}

static void cleanupScratch()
{
  if (!g_scratch.empty())
  {
    nftw(g_scratch.c_str(), rmEntry, 16, FTW_DEPTH | FTW_PHYS);
  }
}

// The input file extension doxygen should see for target <name>.
static std::string extensionFor(const std::string &name)
{
  if (name == "layout") return "xml";
  return name; // cpp cs dox f90 java l m md py vhd tag msc
}

static bool copyFile(const char *from, const std::string &to)
{
  FILE *in = fopen(from, "rb");
  if (!in) { perror(from); return false; }
  FILE *out = fopen(to.c_str(), "wb");
  if (!out) { perror(to.c_str()); fclose(in); return false; }
  char buf[65536];
  size_t n;
  bool ok = true;
  while ((n = fread(buf, 1, sizeof(buf), in)) > 0)
  {
    if (fwrite(buf, 1, n, out) != n) { ok = false; break; }
  }
  if (ferror(in)) ok = false;
  fclose(in);
  if (fclose(out) != 0) ok = false;
  return ok;
}

int main(int argc, char **argv)
{
  if (argc == 3 && argv[1][0] != '-' && strchr(argv[1], '/') == nullptr)
  {
    std::string name(argv[1]);
    std::string cfg = std::string(DOXYFUZZ_CFG_DIR) + "/" + name + ".cfg";
    if (access(cfg.c_str(), R_OK) != 0) { fprintf(stderr, "doxyfuzz: no config %s\n", cfg.c_str()); return 2; }

    const char *tmp = getenv("TMPDIR");
    std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/doxyfuzz.XXXXXX";
    if (mkdtemp(&tmpl[0]) == nullptr) { perror("doxyfuzz: mkdtemp"); return 2; }
    g_scratch = tmpl;
    atexit(cleanupScratch);
    if (__sanitizer_set_death_callback) __sanitizer_set_death_callback(cleanupScratch);

    std::string input = g_scratch + "/input." + extensionFor(name);
    if (!copyFile(argv[2], input)) return 2;

    setenv("DOXYFUZZ_INPUT", input.c_str(), 1);
    setenv("DOXYFUZZ_INPUT_DIR", g_scratch.c_str(), 1);
    setenv("DOXYFUZZ_OUT", (g_scratch + "/out").c_str(), 1);
    setenv("DOXYFUZZ_CFG_DIR", DOXYFUZZ_CFG_DIR, 1);
    char *args[] = { argv[0], &cfg[0], nullptr };
    if (name == "dox" || name == "msc") return doxygen_original_main(2, args);
    initDoxygen();
    readConfiguration(2, args);
    checkConfiguration();
    adjustConfiguration();
    parseInput();
    return 0;
  }
  return doxygen_original_main(argc, argv);
}
