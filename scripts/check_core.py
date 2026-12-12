#!/usr/bin/env python3
"""Run canonical core XCTest bodies with swiftc when XCTest/SwiftPM is unavailable.

Usage: python3 scripts/check_core.py
Uses temporary files only; XCTest remains the canonical suite for Xcode/CI.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ASSERTIONS = r'''
import Foundation
class XCTestCase {}
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    precondition(a == b, "Equal failed: \(a) vs \(b) \(message), \(file):\(line)")
}
func XCTAssertTrue(_ a: Bool, file: StaticString = #filePath, line: UInt = #line) { precondition(a, "Expected true, \(file):\(line)") }
func XCTAssertFalse(_ a: Bool, file: StaticString = #filePath, line: UInt = #line) { precondition(!a, "Expected false, \(file):\(line)") }
func XCTAssertNil<T>(_ a: T?, file: StaticString = #filePath, line: UInt = #line) { precondition(a == nil, "Expected nil, \(file):\(line)") }
func XCTAssertNotNil<T>(_ a: T?, file: StaticString = #filePath, line: UInt = #line) { precondition(a != nil, "Expected non-nil, \(file):\(line)") }
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
    do { _ = try expression(); preconditionFailure("Expected error, \(file):\(line)") } catch {}
}
'''

source = (ROOT / 'Tests/DoudizhuCoreTests/CoreTests.swift').read_text()
source = source.replace('import XCTest', '').replace('@testable import DoudizhuCore', '')
source = source.replace('#filePath', '"' + str(ROOT / 'Tests/DoudizhuCoreTests/CoreTests.swift') + '"')
methods = re.findall(r'func (test\w+)\(\)\s*(throws)?\s*\{', source)
assert methods, 'No test methods found'
calls = '\n'.join(('try ' if throwing else '') + f'tests.{name}()' for name, throwing in methods)
with tempfile.TemporaryDirectory(prefix='doudizhu-core-') as work:
    work = Path(work)
    kit_sources = sorted((ROOT.parents[1] / 'CardTableKit/Sources/CardTableKitCore').glob('*.swift'))
    assert kit_sources, 'CardTableKitCore sources not found'
    subprocess.run([
        'swiftc', '-O', '-parse-as-library', '-emit-module', '-emit-library',
        '-module-name', 'CardTableKitCore', *map(str, kit_sources),
        '-o', str(work / 'libCardTableKitCore.dylib')
    ], check=True, timeout=120)
    main = work / 'main.swift'
    main.write_text(ASSERTIONS + source + '\nlet tests = CoreTests()\n' + calls + f'\nprint("PASS: {len(methods)} canonical core test groups")\n')
    sources = sorted((ROOT / 'Sources/DoudizhuCore').glob('*.swift'))
    binary = work / 'core-tests'
    subprocess.run([
        'swiftc', '-O', '-I', str(work), '-L', str(work), '-lCardTableKitCore',
        '-Xlinker', '-rpath', '-Xlinker', str(work),
        *map(str, sources), str(main), '-o', str(binary)
    ], check=True, timeout=120)
    subprocess.run([str(binary)], check=True, timeout=120)
