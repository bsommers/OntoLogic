# OntoLogic: Documentation Index

Welcome to the OntoLogic documentation folder. This directory contains detailed descriptions of the compiler's purpose, design, pipeline internals, and user guides.

---

## 📚 Documents

1.  **[Purpose & Motivation](file:///home/bill/src/grok/OntoLogic/docs/purpose_and_motivation.md)**: Explains the operational problem of distributed logic drift in IoT fleets and how OntoLogic's "Logic-as-Code" provides a single source of truth.
2.  **[Compiler Architecture](file:///home/bill/src/grok/OntoLogic/docs/architecture.md)**: Details the parser frontend, FOL intermediate representation (AST), validation linter, and multi-target compilation emitters.
3.  **[User Guide](file:///home/bill/src/grok/OntoLogic/docs/using.md)**: Provides S-expression syntax specifications, CLI flags, build configurations, and diagram rendering instructions.
4.  **[Suggested Improvements](file:///home/bill/src/grok/OntoLogic/docs/SUGGESTED_IMPROVEMENTS.md)**: Critical architectural review, bug audits, semantic gaps, and prioritized modernization roadmap.

---

## ⚡ Quick Start

To parse and validate a logic schema, run:
```bash
stack exec ontologic-exe -- -i logic/fleet.logic -t lint -o .
```

To transpile a logic schema into Python Pydantic models, run:
```bash
stack exec ontologic-exe -- -i logic/fleet.logic -t python -o generated/
```
