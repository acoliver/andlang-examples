# Andlang Codegen Quality Probe Results

## Probe Summary

**Test:** FAT12 cluster chain traversal (1000-entry chain), string parsing, interrupt dispatch  
**Binary size:** 41 KB (Mach-O 64-bit arm64)  
**Execution time:** < 1ms (instant)  
**Memory:** 1.49 MB resident (includes runtime)  
**Output:** Correct (FAT chain length: 500, filename: DIR, IRQ 33 -> handler 3)

## Findings

### Positive
1. **Tight loops work:** FAT12 traversal completed instantly (500 iterations in < 1ms)
2. **String manipulation works:** Command-line parsing produced correct output
3. **Match dispatch works:** Interrupt dispatch table returned correct handler
4. **No runtime bloat:** 41 KB binary for a simple probe is reasonable

### Concerns
1. **Runtime overhead:** 1.49 MB resident for a 41 KB binary suggests significant runtime overhead (likely std.io, List allocation)
2. **No 16-bit codegen:** Binary is 64-bit arm64; we need to determine if Andlang can target 8086 real mode
3. **List allocation:** Using `List[u16]` for the FAT table is convenient but may not be optimal for memory-constrained environments (allocation overhead vs. static array)

### Critical Unknowns
1. **Can Andlang target 16-bit real mode?** The probe generated 64-bit arm64 code. For DOS, we need 8086 machine code or a way to run 64-bit code under DOSBox (unlikely).
2. **Code density:** If Andlang's generated code is 2-3x larger than hand-written 8086 assembly, the 79 KB kernel+shell limit becomes impossible.
3. **Segment arithmetic:** Real mode uses segment:offset pointers (e.g., 0x1234:0x5678). Andlang's type system may not support this natively.

## Recommendations

### Path A: Pure Andlang (if 16-bit codegen exists)
- Continue with Andlang for the entire DOS reimplementation
- Validate code density against hand-written assembly
- Risk: unknown if Andlang supports 16-bit targets

### Path B: Hybrid (Andlang + assembly FFI)
- Write hot paths (FAT traversal, interrupt dispatch, sector I/O) in 8086 assembly
- Write cold paths (command parsing, batch interpreter) in Andlang
- Use FFI to call assembly from Andlang
- Risk: increased complexity, but guarantees tight code

### Path C: Andlang as boot stub loader
- Write a minimal 8086 boot stub in assembly that loads Andlang-generated code
- Run Andlang code in protected mode or as a DOS Extender (DOS/4GW style)
- Risk: defeats the purpose of "tight code" but may be the only viable path

## Next Steps

1. **Determine Andlang's target capabilities:** Does it support 8086/16-bit real mode? If not, can it at least generate 32-bit protected mode code that runs under DOSBox?
2. **Measure code density:** Compare a hand-written 8086 FAT12 traversal against the Andlang-generated version (if 16-bit codegen exists)
3. **Prototype segment arithmetic:** Write a small Andlang program that uses segment:offset pointers (if the language supports it)

## Conclusion

The probe demonstrates that Andlang can generate correct, fast code for tight loops, string manipulation, and dispatch tables. However, the critical blocker is **target architecture**: we need 8086 real-mode machine code to run as DOS, and the probe generated 64-bit arm64 code.

Without 16-bit codegen support, the DOS reimplementation must either:
- Use assembly FFI for all hot paths (Path B)
- Run Andlang code under a DOS extender (Path C)
- Be abandoned in favor of a language with better low-level support

The next action is to investigate Andlang's target architecture support and determine whether 16-bit codegen is feasible.
