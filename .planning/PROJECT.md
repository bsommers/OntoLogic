# OntoLogic Project Context

## What This Is
OntoLogic is a formal First-Order Logic (FOL) domain-specific language compiler, semantic linter, automated multi-prover SMT theorem prover, language server (LSP), and multi-target code & schema generator written in Haskell (GHC 9.4.8).

## Core Value Proposition
Compiles high-integrity formal ontological specifications (BFO 2020, CCO, UCO, STIX/ATT&CK, OCSF, NIST AI RMF) into production software artifacts, API contracts, graph database schemas, and SMT theorem prover theories with zero schema drift.

## Target Users
- Enterprise Knowledge Engineers & Ontologists (BFO/CCO/OWL modeling)
- Security Architects & SOC Engineers (STIX, ATT&CK, OCSF telemetry)
- Distributed Systems Engineers & Polyglot Developers (Java, Python, Rust, Go, TypeScript, C++, Protobuf)
- Automated Reasoning & Formal Verification Engineers (Z3, CVC5, Vampire SMT proofs)

## Tech Stack
- **Compiler Core**: Haskell (GHC 9.4.8), Megaparsec, Aeson, Containers, Process
- **Build System**: Stack / Cabal
- **Automated Solvers**: Z3, CVC5, Vampire
- **Model Test Harness**: Gradle 8.5, OpenJDK 17 (Jakarta Bean Validation), rustc, go vet, python3/pydantic, g++ (C++20), npm (TypeScript/Zod)
- **Editor Tooling**: JSON-RPC stdio Language Server (`ontologic-lsp`), VS Code Extension (`editors/vscode`)
