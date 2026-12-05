package winop.targets;

import java.util.HashMap;
import java.util.Map;

// Protocol 1 for the Java targets. The contract itself (target.json, launch, duties, state file, standard screen) is
// PROTOCOL.md at the repository root: change it there first.

/** The command line of protocol 1: every argument is a "--name value" pair: --state <path> --x <px> --y <px> [--mode <m> ...] */
public final class TargetArgs {
    private TargetArgs() {}

    static final String USAGE = "usage: --state <path> --x <px> --y <px> [--name value ...]";

    /** Throws IllegalArgumentException (message: the usage line) when --state, --x or --y is missing or invalid, or a name has no value */
    public static Map<String, String> parse(String[] args) {
        if (args.length % 2 != 0) throw new IllegalArgumentException(USAGE); // the last name has no value
        var d = new HashMap<String, String>();
        for (int i = 0; i + 1 < args.length; i += 2) d.put(args[i].replaceFirst("^-+", ""), args[i + 1]);
        try {
            if (!d.containsKey("state")) throw new NumberFormatException();
            Integer.parseInt(d.getOrDefault("x", ""));
            Integer.parseInt(d.getOrDefault("y", ""));
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(USAGE);
        }
        return d;
    }

    /**
     * parse, or on a usage error print the usage line to stderr and end the process with exit code 2. Call it first in
     * main, before any toolkit starts: System.exit ends the process directly, so the jpackage launcher shows no
     * "Failed to launch JVM" dialog (it does for an exception thrown out of main).
     */
    public static Map<String, String> parseOrExit(String[] args) {
        try {
            return parse(args);
        } catch (IllegalArgumentException e) {
            System.err.println(e.getMessage());
            System.exit(2);
            throw e; // not reached
        }
    }
}
