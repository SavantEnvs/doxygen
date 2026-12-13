# mayhem/sancov_scope.cmake — included into the fuzz build (build-fuzz/) by mayhem/build.sh through
# -DCMAKE_PROJECT_INCLUDE. It limits SanCov edge instrumentation to doxygen's input parsers.
#
# Why: all 14 targets share one ~750k-counter binary. Instrumenting all of it (startup, config,
# bundled deps, the output generators) fills Mayhem's ~64k coverage map on the first seed, so new
# parser paths stop registering and the testsuite never grows. ASan+UBSan stay on everywhere; only
# the coverage flag is scoped.
#
# The flag goes on each compile command line as a per-source/per-target COMPILE_OPTIONS property,
# never through -fsanitize-coverage-allowlist= (SPEC §6.2 item 17: ccache does not hash that file).
# The flag itself comes from build.sh as DOXYFUZZ_SANCOV_FLAGS (empty when building without
# sanitizers, which then also means no coverage).

if(DOXYFUZZ_SANCOV_FLAGS)
  function(doxyfuzz_scope_sancov)
    separate_arguments(_cov UNIX_COMMAND "${DOXYFUZZ_SANCOV_FLAGS}")
    set(_gen "${PROJECT_BINARY_DIR}/generated_src")
    set(_src "${PROJECT_SOURCE_DIR}/src")
    # Language scanners, the comment/doc-command parsers, preprocessor and their helper lexers
    # (flex/bison output in generated_src/), plus the hand-written parsers each target feeds.
    set(_files
      ${_gen}/scanner.cpp ${_gen}/pre.cpp ${_gen}/commentscan.cpp ${_gen}/commentcnv.cpp
      ${_gen}/doctokenizer.cpp ${_gen}/pyscanner.cpp ${_gen}/fortranscanner.cpp
      ${_gen}/lexscanner.cpp ${_gen}/declinfo.cpp ${_gen}/defargs.cpp ${_gen}/constexp.cpp
      ${_gen}/ce_parse.cpp
      ${_src}/docparser.cpp ${_src}/docnode.cpp ${_src}/markdown.cpp ${_src}/tagreader.cpp
      ${_src}/layout.cpp ${_src}/vhdljjparser.cpp)
    set_property(SOURCE ${_files} DIRECTORY "${_src}" APPEND PROPERTY COMPILE_OPTIONS ${_cov})
    # The Doxyfile parser (doxygen-doxyfile) lives in the doxycfg library.
    set_property(SOURCE ${_gen}/configimpl.cpp DIRECTORY "${_src}" APPEND PROPERTY COMPILE_OPTIONS ${_cov})
    # Whole parser libraries: the VHDL parser, the XML reader (tag files, layout) and mscgen.
    foreach(_t vhdlparser xml mscgen)
      set_property(TARGET ${_t} APPEND PROPERTY COMPILE_OPTIONS ${_cov})
    endforeach()
  endfunction()
  # Run once the whole tree is configured, when every target and source above exists.
  cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL doxyfuzz_scope_sancov)
endif()
