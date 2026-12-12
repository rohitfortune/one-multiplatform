#!/usr/bin/env python3
"""Filter generated, schema, and entrypoint files from coverage/lcov.info
and print a summary of raw vs. filtered unit test coverage."""

from pathlib import Path
import sys

EXCLUDED_EXACT = {
    "lib/data/database/tables.dart",
    "lib/main.dart",
}
EXCLUDED_SUFFIXES = (
    ".g.dart",
    ".freezed.dart",
)


def is_excluded(source_file: str) -> bool:
    normalized = source_file.replace("\\", "/")
    return normalized in EXCLUDED_EXACT or normalized.endswith(EXCLUDED_SUFFIXES)


def parse_and_filter(lcov_path: Path, filtered_path: Path) -> None:
    if not lcov_path.exists():
        print(f"Error: {lcov_path} not found. Run `flutter test --coverage` first.")
        sys.exit(1)

    raw_hit = 0
    raw_found = 0
    filt_hit = 0
    filt_found = 0
    uncovered_by_file: dict[str, tuple[int, int, list[int]]] = {}
    filtered_blocks: list[str] = []

    current_sf: str | None = None
    current_lines: list[str] = []
    file_hit = 0
    file_found = 0
    file_uncov: list[int] = []

    def flush_record() -> None:
        nonlocal raw_hit, raw_found, filt_hit, filt_found
        if current_sf is None:
            return
        raw_hit += file_hit
        raw_found += file_found
        if not is_excluded(current_sf):
            filt_hit += file_hit
            filt_found += file_found
            filtered_blocks.append("\n".join(current_lines))
            if file_uncov:
                uncovered_by_file[current_sf] = (file_hit, file_found, list(file_uncov))

    for raw_line in lcov_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if line.startswith("SF:"):
            current_sf = line[3:]
            current_lines = [raw_line]
            file_hit = 0
            file_found = 0
            file_uncov = []
        elif current_sf is not None:
            current_lines.append(raw_line)
            if line.startswith("DA:"):
                ln_str, cnt_str = line[3:].split(",", 1)
                ln = int(ln_str)
                cnt = int(cnt_str)
                file_found += 1
                if cnt > 0:
                    file_hit += 1
                else:
                    file_uncov.append(ln)
            elif line == "end_of_record":
                flush_record()
                current_sf = None
                current_lines = []

    filtered_path.write_text("\n".join(filtered_blocks) + "\n", encoding="utf-8")

    raw_pct = (raw_hit * 100.0 / raw_found) if raw_found else 0.0
    filt_pct = (filt_hit * 100.0 / filt_found) if filt_found else 0.0
    print(f"Raw coverage:      {raw_hit}/{raw_found} ({raw_pct:.2f}%), uncovered: {raw_found - raw_hit}")
    print(f"Filtered coverage: {filt_hit}/{filt_found} ({filt_pct:.2f}%), uncovered: {filt_found - filt_hit}")
    print(f"Wrote filtered LCOV to {filtered_path}")
    print("\nRemaining uncovered lines (filtered):")
    for sf, (h, t, uncov) in sorted(
        uncovered_by_file.items(), key=lambda x: len(x[1][2]), reverse=True
    ):
        pct = h * 100.0 / t if t else 0.0
        print(f"  {len(uncov):3d} ({h}/{t}, {pct:.1f}%): {sf} -> {uncov}")


if __name__ == "__main__":
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("coverage/lcov.info")
    dst = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("coverage/lcov_filtered.info")
    parse_and_filter(src, dst)
