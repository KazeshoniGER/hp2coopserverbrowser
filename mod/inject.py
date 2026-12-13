"""Runs the co-op mod's unrealscript-injector with a safe cleanup step.

Usage (from the build folder that holds compiler_settings*.json):
    python -I inject.py <path to unrealscript-injector>

The stock injector deletes every .uc file under the game folder that it did
not write in this run, which also hits M212's own sources (M212Share) and any
tool folder placed inside the game folder. Here cleanup only touches the
folder the injector itself owns: <game>/HGame/Classes.
"""
import argparse
import sys
import traceback


def main():
    injector = sys.argv[1]
    sys.path.insert(0, injector)

    import compiler.base as base
    import compiler.compiler as comp
    import compiler.preprocessor as preprocessor
    import compiler.reader as reader
    import compiler.tester as tester
    import compiler.writer as writer

    original_cleanup = writer.cleanup

    def safe_cleanup(out, written):
        return original_cleanup(out.rstrip('/\\') + '/HGame/Classes/', written)

    writer.cleanup = safe_cleanup

    args = argparse.Namespace(profile='default', verbose=False, once=True,
                              base=base, compiler=comp, reader=reader,
                              writer=writer, tester=tester,
                              preprocessor=preprocessor)
    try:
        comp.run(args)
    except Exception:
        traceback.print_exc()
        print('compile error')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
