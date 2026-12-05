package winop.targets;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;

/** Writes the state file when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM. */
public final class StateFile {
    private final Path path;
    private final Path tmp;
    private final String target;
    private String last = "";
    private long seq;

    public StateFile(String path, String target) {
        this.path = Path.of(path).toAbsolutePath();
        this.tmp = Path.of(path + ".tmp").toAbsolutePath();
        this.target = target;
    }

    /** Newlines as \n */
    public static String lines(String s) {
        return s.replace("\r\n", "\n").replace('\r', '\n');
    }

    /** rects == null writes "rects": null */
    public void update(long hwnd, Json state, Json rects) {
        String body = new Json().put("ready", true).put("state", state).put("rects", rects).toString();
        if (body.equals(last)) return;
        String text = "{\"protocol\":1,\"target\":" + Json.quote(target) + ",\"pid\":" + ProcessHandle.current().pid()
                + ",\"hwnd\":" + hwnd + ",\"seq\":" + (seq + 1) + "," + body.substring(1);
        try {
            Files.writeString(tmp, text, StandardCharsets.UTF_8); // Java writes no BOM
            // MoveFileEx(MOVEFILE_REPLACE_EXISTING) on Windows
            Files.move(tmp, path, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            return; // a reader holds it; retried on the next tick
        }
        last = body;
        seq++;
    }
}
