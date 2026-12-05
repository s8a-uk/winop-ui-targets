package winop.targets;

/** Builds one JSON object, member by member, in insertion order. */
public final class Json {
    private final StringBuilder b = new StringBuilder("{");

    public Json put(String key, String value) {
        key(key);
        quote(b, value);
        return this;
    }

    public Json put(String key, long value) {
        key(key);
        b.append(value);
        return this;
    }

    public Json put(String key, boolean value) {
        key(key);
        b.append(value);
        return this;
    }

    /** value == null writes null */
    public Json put(String key, Json value) {
        key(key);
        b.append(value == null ? "null" : value.toString());
        return this;
    }

    /** [x, y, w, h] */
    public Json rect(String key, int x, int y, int w, int h) {
        key(key);
        b.append('[').append(x).append(',').append(y).append(',').append(w).append(',').append(h).append(']');
        return this;
    }

    /** [x, y, w, h] of a rect in fractional px, rounded edge by edge (PROTOCOL.md): w = round(x + w) - round(x) */
    public Json rect(String key, double x, double y, double w, double h) {
        int left = round(x), top = round(y);
        return rect(key, left, top, round(x + w) - left, round(y + h) - top);
    }

    /** Rounds half away from zero, like C's lround and MulDiv (Math.round rounds -2.5 to -2) */
    public static int round(double v) {
        return (int) (v < 0 ? -Math.floor(-v + 0.5) : Math.floor(v + 0.5));
    }

    private void key(String k) {
        if (b.length() > 1) b.append(',');
        quote(b, k);
        b.append(':');
    }

    @Override
    public String toString() {
        return b + "}";
    }

    public static String quote(String s) {
        var sb = new StringBuilder(s.length() + 2);
        quote(sb, s);
        return sb.toString();
    }

    /**
     * A JSON string: quotes, backslashes and control characters escaped; unpaired surrogates as \\uXXXX (they have no
     * UTF-8 form), and U+2028 / U+2029 (line breaks to JavaScript) too
     */
    public static void quote(StringBuilder b, String s) {
        b.append('"');
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '"' -> b.append("\\\"");
                case '\\' -> b.append("\\\\");
                case '\n' -> b.append("\\n");
                case '\r' -> b.append("\\r");
                case '\t' -> b.append("\\t");
                case '\b' -> b.append("\\b");
                case '\f' -> b.append("\\f");
                default -> {
                    boolean pairedHigh = Character.isHighSurrogate(c) && i + 1 < s.length() && Character.isLowSurrogate(s.charAt(i + 1));
                    if (pairedHigh) {
                        b.append(c).append(s.charAt(++i));
                    } else if (c < 0x20 || Character.isSurrogate(c) || c == '\u2028' || c == '\u2029') {
                        b.append(String.format("\\u%04x", (int) c));
                    } else {
                        b.append(c);
                    }
                }
            }
        }
        b.append('"');
    }
}
