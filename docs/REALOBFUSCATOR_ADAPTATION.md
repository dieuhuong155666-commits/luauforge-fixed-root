# Adapted VM design notes

LuauForge remains the primary implementation. The reference project's standalone
Rust register VM, parser, runtime and source files are not embedded or linked.
Only general architecture ideas are independently adapted to the existing
LuauForge AST basic-block VM.

| Reference concept | LuauForge adaptation | Boundary |
| --- | --- | --- |
| Physical record shuffle | Independent shuffle of handler installation order | Logical CFG IDs stay unchanged |
| Opcode aliases / operand layouts | Three per-build affine dispatch-key layouts in disjoint numeric domains | Aliases select AST block handlers, not register instructions |
| Contextual record encoding | Quadratic per-block context tag mixed into key, alias and bank | Reversible build-specific encoding, not encryption |
| Scattered VM graph | Existing four handler banks and randomized sparse register slots | No per-expression register bytecode is claimed |
| Lazy/prototype string handling | Per-script lazy decoder/cache with feedback stream and affine byte lookup | Plaintext exists after first access |
| Instruction fusion | Existing safe parallel-assignment merge in AST blocks | Side-effecting calls and upvalue hazards are excluded |

The reference is GPL-3.0-only. No reference source code or binary is copied into
this release; implementation changes are original LuauForge code informed by
publicly described design concepts. The reference project's license remains in
the supplied reference archive and is not a license for this project.

These techniques raise static reconstruction cost but are not cryptographic
confidentiality. A client runtime can be instrumented and decoded values can be
observed after execution. Roblox behavior must be validated on the target runtime.
