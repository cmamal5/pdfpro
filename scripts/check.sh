#!/bin/zsh
# Headless checks for the PDF services (merge, split, stamping, redaction, encryption, OCR, compression).
set -e
cd "$(dirname "$0")/.."
mkdir -p .build/checks
swiftc -O -o .build/checks/service-checks Tests/ServiceChecks/main.swift Sources/PDFPro/Services/*.swift
.build/checks/service-checks 2>&1 | grep -v "addTextFromVisionDocument\|PDFDocument is nil"
