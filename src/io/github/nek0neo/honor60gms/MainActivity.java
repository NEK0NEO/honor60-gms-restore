package io.github.nek0neo.honor60gms;

import android.app.*;
import android.content.*;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.security.MessageDigest;
import java.util.concurrent.*;

public class MainActivity extends Activity {
  private static final String BASE = "/data/adb/honor60-gms-restore";
  private static final String GHOSTLOCK_URL = "https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/tools/GhostLock-HonorFne-ThirdParty.apk";
  private static final String REPO_URL = "https://github.com/NEK0NEO/honor60-gms-restore";
  private static final String APP_VERSION = "v1.2.1";

  private final ExecutorService work = Executors.newSingleThreadExecutor();
  private final Handler ui = new Handler(Looper.getMainLooper());
  private TextView state, log;
  private Button restore, check, repair, undo, copyDiag, copyAi;
  private volatile boolean busy;
  private volatile boolean dead;

  private int dp(int n) { return (int)(getResources().getDisplayMetrics().density * n); }
  private TextView text(String s, int size, int color) {
    TextView t = new TextView(this);
    t.setText(s);
    t.setTextSize(size);
    t.setTextColor(color);
    return t;
  }
  private GradientDrawable card(int color) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    d.setCornerRadius(dp(16));
    return d;
  }
  private void append(String s) { ui.post(() -> { if (!dead) log.append(s + "\n"); }); }
  private void setState(String s) { ui.post(() -> { if (!dead) state.setText(s); }); }
  private void setBusy(boolean b) {
    busy = b;
    ui.post(() -> {
      if (!dead) {
        restore.setEnabled(!b);
        check.setEnabled(!b);
        repair.setEnabled(!b);
        undo.setEnabled(!b);
        copyDiag.setEnabled(!b);
        copyAi.setEnabled(!b);
      }
    });
  }

  private Button button(LinearLayout parent, String title, boolean primary) {
    Button b = new Button(this);
    b.setText(title);
    b.setAllCaps(false);
    b.setTextSize(16);
    b.setTextColor(primary ? Color.WHITE : Color.rgb(22, 80, 65));
    b.setBackground(card(primary ? Color.rgb(22, 107, 84) : Color.rgb(226, 237, 231)));
    LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(52));
    lp.topMargin = dp(10);
    parent.addView(b, lp);
    return b;
  }

  private Button subtleButton(LinearLayout parent, String title) {
    Button b = new Button(this);
    b.setText(title);
    b.setAllCaps(false);
    b.setTextSize(14);
    b.setTextColor(Color.rgb(44, 72, 62));
    b.setBackground(card(Color.rgb(235, 241, 237)));
    LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(44));
    lp.topMargin = dp(8);
    parent.addView(b, lp);
    return b;
  }

  private static boolean isArm64() {
    for (String abi : Build.SUPPORTED_ABIS) {
      if ("arm64-v8a".equals(abi)) return true;
    }
    return false;
  }

  private static boolean isHardSupported() {
    return Build.VERSION.SDK_INT >= 34 && isArm64();
  }

  private static String firmwareTier() {
    String model = Build.MODEL != null ? Build.MODEL : "";
    String display = Build.DISPLAY != null ? Build.DISPLAY : "";
    if ("LSA-AN00".equals(model)) {
      if ("LSA-AN00 8.0.0.224".equals(display) || display.startsWith("LSA-AN00 8.0.0.224(")) {
        return "verified_224";
      }
      if ("LSA-AN00 8.0.0.221".equals(display) || display.startsWith("LSA-AN00 8.0.0.221(")) {
        return "upstream_221";
      }
    }
    return "untested";
  }

  private void openUrl(String url) {
    try {
      startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
    } catch (Exception e) {
      Toast.makeText(this, "无法打开浏览器，请手动访问：" + url, Toast.LENGTH_LONG).show();
    }
  }

  private void openStoreSettings() {
    try {
      Intent intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:com.android.vending"));
      startActivity(intent);
    } catch (Exception e) {
      setState("无法打开 Play 商店系统设置，请先确认三件套已恢复部署。");
    }
  }

  private void showUntestedNotice() {
    new AlertDialog.Builder(this)
      .setTitle("未实测设备使用须知")
      .setMessage(
        "本工具仅在荣耀60 LSA-AN00 8.0.0.224 实测通过；8.0.0.221 沿用上游实测。其他机型/版本（包括荣耀50 NTH-AN00）均属未实测，可自行尝鲜，但不保证成功，也不承诺适配。\n\n"
        + "【尝试前】\n"
        + "1. 保存好所有重要数据，确保能长按电源键强制重启；不要在有未保存工作或重要主力机上尝试。\n"
        + "2. 仅使用官方 GhostLock + KernelSU 获取临时 Root；不要同时使用其他 Google 安装器或改包。\n"
        + "3. 若之前装过用户版 GSF/GMS/Play 商店，先点击“检查状态”查看提示；最好先记下版本或卸载，减少未知冲突。\n\n"
        + "【如果失败】\n"
        + "1. 黑屏或卡住先等 1–3 分钟；仍无反应再长按电源键强制重启。工具只做内存挂载，不写系统分区；重启后临时挂载与临时 Root 会消失。\n"
        + "2. 重启后不要连续重试；重新拿到临时 Root，打开本 App 点击“检查状态”和“复制脱敏诊断日志”。\n"
        + "3. 已知反馈：荣耀50 NTH-AN00 8.0.0.224 走未实测 Bind 路径时，system_server 未重新启动并导致整机重启；重启后挂载消失、恢复未完成。\n\n"
        + "【规范反馈必须提供】\n"
        + "机型与完整系统版本；临时 Root 工具及版本；本次点了哪个按钮、等待多久、手机是自动重启还是手动重启；之前装过哪些 Google 组件或安装器；脱敏诊断日志全文。可发 GitHub Issue 或酷安评论区。\n\n"
        + "【直接求助 AI】\n"
        + "点击辅助区的“复制给 AI 的求助模板（含诊断日志）”，补全模板占位项后粘贴给任意 AI 助手分析。AI 建议仅供参考；不确定的高风险操作不要执行。\n\n"
        + "完整使用须知与反馈模板：项目仓库 docs/USAGE_NOTICE.md。"
      )
      .setNeutralButton("打开项目仓库", (d, w) -> openUrl(REPO_URL))
      .setPositiveButton("关闭", null)
      .show();
  }

  private void showGuideDialog() {
    new AlertDialog.Builder(this)
      .setTitle("使用教程与临时 Root 说明")
      .setMessage(
        "本 App 不包含也不提供提权漏洞工具，仅用于获取临时 Root 后一键恢复谷歌三件套：\n\n"
        + "1. 每次整机重启后，临时 Root 与内存挂载均会失效。\n"
        + "2. 请先通过 GhostLock + KernelSU 重新获取临时 Root，并在 KernelSU 中授予本 App Root 权限。\n"
        + "3. 回到本 App 点击「一键恢复」；等待 1–3 分钟系统服务重新加载后，打开 Play 商店验证登录与下载。\n"
        + "4. 若 Play 商店登录无反应，请点「仅修复联网与下载」，或点「Play 商店应用设置」清除数据并关闭电池优化/自动管理。\n\n"
        + "项目源码（Apache-2.0）：\n" + REPO_URL + "\n\n"
        + "第三方临时 Root 参考（不含在本 APK 内；注意原仓库 Releases 里不是本体，APK 位于源码 tools/ 目录）：\n" + GHOSTLOCK_URL)
      .setPositiveButton("打开项目仓库", (d, w) -> openUrl(REPO_URL))
      .setNeutralButton("打开 GhostLock", (d, w) -> openUrl(GHOSTLOCK_URL))
      .setNegativeButton("关闭", null)
      .show();
  }

  @Override
  public void onCreate(Bundle saved) {
    super.onCreate(saved);
    getWindow().setStatusBarColor(Color.rgb(246, 248, 244));
    getWindow().setNavigationBarColor(Color.rgb(246, 248, 244));
    getWindow().getDecorView().setSystemUiVisibility(
      View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);

    ScrollView scroll = new ScrollView(this);
    scroll.setBackgroundColor(Color.rgb(246, 248, 244));
    LinearLayout body = new LinearLayout(this);
    body.setOrientation(LinearLayout.VERTICAL);
    body.setPadding(dp(22), dp(26), dp(22), dp(32));
    scroll.addView(body);
    setContentView(scroll);

    String tier = firmwareTier();
    String badgeText;
    int badgeColor = Color.rgb(22, 107, 84);
    if (!isHardSupported()) {
      badgeText = APP_VERSION + " · 当前设备不满足 Android 14 (SDK34+) 与 arm64";
      badgeColor = Color.rgb(176, 56, 42);
    } else if ("verified_224".equals(tier)) {
      badgeText = APP_VERSION + " · 荣耀60 8.0.0.224（已实测 · Bind 合并模式）";
    } else if ("upstream_221".equals(tier)) {
      badgeText = APP_VERSION + " · 荣耀60 8.0.0.221（自动沿用上游 Overlay 模式）";
      badgeColor = Color.rgb(168, 104, 18);
    } else {
      badgeText = APP_VERSION + " · 未实测设备/版本（Bind 尝鲜模式）";
      badgeColor = Color.rgb(176, 86, 24);
    }

    TextView badge = text(badgeText, 13, badgeColor);
    badge.setTypeface(null, Typeface.BOLD);
    body.addView(badge);

    TextView title = text("荣耀60 谷歌服务恢复", 28, Color.rgb(22, 36, 30));
    title.setTypeface(null, Typeface.BOLD);
    title.setPadding(0, dp(8), 0, dp(8));
    body.addView(title);

    TextView intro = text("临时 Root 环境下，通过内存挂载恢复 GSF / GMS / Play 商店为系统特权应用。", 15, Color.rgb(79, 93, 84));
    body.addView(intro);

    state = text("尚未检查。请先完成临时 Root 并在 KernelSU 中允许本 App 获取 Root。", 15, Color.rgb(22, 64, 49));
    state.setPadding(dp(16), dp(16), dp(16), dp(16));
    state.setBackground(card(Color.rgb(229, 239, 232)));
    LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(-1, -2);
    sp.topMargin = dp(18);
    sp.bottomMargin = dp(6);
    body.addView(state, sp);

    restore = button(body, "一键恢复", true);
    check = button(body, "检查状态", false);
    repair = button(body, "仅修复联网与下载", false);
    Button store = button(body, "打开 Play 商店", false);
    undo = button(body, "撤销本 App 的更改", false);

    TextView helperHeader = text("辅助与排障", 13, Color.rgb(92, 106, 98));
    helperHeader.setTypeface(null, Typeface.BOLD);
    helperHeader.setPadding(0, dp(20), 0, dp(2));
    body.addView(helperHeader);

    copyDiag = subtleButton(body, "复制脱敏诊断日志（GitHub / 酷安反馈）");
    copyAi = subtleButton(body, "复制给 AI 的求助模板（含诊断日志）");
    Button untestedNotice = subtleButton(body, "未实测设备使用须知 / 反馈模板");
    Button storeSettings = subtleButton(body, "Play 商店应用设置（清数据 / 电池优化）");
    Button guide = subtleButton(body, "使用教程与 GhostLock 临时 Root 链接");

    TextView note = text(
      "首次准备约需 1.5 GB 可用存储，部署需至少 1 GB 可用内存。不会写入系统分区或自动整机重启。"
      + "本工具基于 smr518/google-services-restore (Apache-2.0) 改造；内置谷歌组件版权归 Google LLC 所有。",
      12, Color.rgb(96, 106, 99));
    note.setPadding(0, dp(18), 0, dp(14));
    body.addView(note);

    log = text("", 12, Color.rgb(74, 84, 78));
    log.setTextIsSelectable(true);
    log.setTypeface(Typeface.MONOSPACE);
    body.addView(log);

    showStartupNotice(tier);

    check.setOnClickListener(v -> execute("status"));
    repair.setOnClickListener(v -> execute("repair"));
    restore.setOnClickListener(v -> onRestoreClicked(tier));
    undo.setOnClickListener(v -> new AlertDialog.Builder(this)
      .setTitle("撤销本 App 的更改")
      .setMessage("只撤销本 App 添加的联网配置和挂载，不删除账号、应用数据或暂存安装包。撤销挂载会短暂重启系统服务；外部脚本或旧版工具创建的挂载不会被移除。请先保存工作。")
      .setNegativeButton("取消", null)
      .setPositiveButton("确认撤销", (d, w) -> execute("undo"))
      .show());
    store.setOnClickListener(v -> {
      try {
        startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.google.android.youtube")).setPackage("com.android.vending"));
      } catch (Exception e) {
        setState("尚未找到 Play 商店，请先恢复部署。");
      }
    });
    copyDiag.setOnClickListener(v -> exportDiag(false));
    copyAi.setOnClickListener(v -> exportDiag(true));
    untestedNotice.setOnClickListener(v -> showUntestedNotice());
    storeSettings.setOnClickListener(v -> openStoreSettings());
    guide.setOnClickListener(v -> showGuideDialog());
  }

  private void showStartupNotice(String tier) {
    String title;
    String msg;
    if (!isHardSupported()) {
      title = "设备不满足硬性条件";
      msg = "当前设备为 " + Build.MODEL + " (Android " + Build.VERSION.RELEASE + " / SDK " + Build.VERSION.SDK_INT + ")。\n\n"
        + "内置 Google 组件硬性要求 Android 14 (SDK34+) 与 arm64-v8a，本设备无法部署（仅可使用撤销或检查状态）。";
    } else if ("verified_224".equals(tier)) {
      title = "已识别荣耀60 8.0.0.224";
      msg = "当前固件已在本分支真机实测通过，将使用 tmpfs+bind 合并模式并仅重启 system_server（不碰 OverlayFS）。\n\n"
        + "注意：临时 Root 与内存挂载在整机重启后会失效，重启后需先重新用 GhostLock 获取临时 Root，再打开本 App 一键恢复。";
    } else if ("upstream_221".equals(tier)) {
      title = "已识别荣耀60 8.0.0.221";
      msg = "当前固件将自动沿用原项目 v1.0.x 实测过的 OverlayFS 挂载路径（本分支未在 221 真机复测）。\n\n"
        + "请先检查状态并保留恢复方式；若出现异常，整机重启即可恢复原始系统。";
    } else {
      title = "未实测设备/固件提示";
      msg = "检测到当前设备为 " + Build.MODEL + " / " + Build.DISPLAY + "。\n\n"
        + "本工具仅在荣耀60 (LSA-AN00) 8.0.0.224 实测通过（8.0.0.221 沿用上游实测逻辑）。其他机型或系统版本未经验证，存在黑屏、失败或需人工重启风险。\n\n"
        + "未实测设备仍可尝鲜，但请先阅读辅助区的《未实测设备使用须知》；失败后请按须知提供脱敏诊断日志并规范反馈，或把诊断日志交给 AI 助手分析。";
    }
    new AlertDialog.Builder(this)
      .setTitle(title)
      .setMessage(msg)
      .setPositiveButton("先检查状态", (d, w) -> execute("status"))
      .setNegativeButton("稍后再说", null)
      .show();
  }

  private void onRestoreClicked(String tier) {
    if (!isHardSupported()) {
      new AlertDialog.Builder(this)
        .setTitle("无法部署")
        .setMessage("内置组件需要 Android 14 (SDK34+) 与 arm64-v8a，当前设备不满足硬性要求。")
        .setPositiveButton("知道了", null)
        .show();
      return;
    }
    if ("untested".equals(tier)) {
      new AlertDialog.Builder(this)
        .setTitle("高危提示：未实测设备/固件")
        .setMessage("当前设备（" + Build.MODEL + " / " + Build.DISPLAY + "）不在实测列表中。\n\n"
          + "继续执行将以 tmpfs+bind 合并模式尝试部署并重启 system_server，可能导致短暂黑屏、系统服务卡死或整机重启（临时 Root 会丢失）。重启后内存挂载会消失，不写系统分区。\n\n"
          + "尝试前请确认已保存工作并阅读《未实测设备使用须知》；失败后需按须知提供规范反馈（含脱敏诊断日志），或直接把诊断交给 AI 助手分析。\n\n"
          + "已知失败反馈：荣耀50 NTH-AN00 8.0.0.224 走未实测 Bind 路径时 system_server 未恢复并整机重启。请勿反复尝试。")
        .setNegativeButton("取消", null)
        .setNeutralButton("查看使用须知", (d, w) -> showUntestedNotice())
        .setPositiveButton("我已阅读须知，继续", (d, w) -> new AlertDialog.Builder(this)
          .setTitle("二次确认（未实测尝鲜）")
          .setMessage("请确认已保存其他应用中的工作，且清楚重启后可恢复系统。确定现在以 Bind 模式尝试恢复吗？\n\n"
            + "若失败：不要连续重试；先强制重启并重新获取临时 Root，再点“检查状态”和“复制脱敏诊断日志”，按使用须知反馈或直接交给 AI 助手分析。")
          .setNegativeButton("放弃", null)
          .setPositiveButton("仍要尝试恢复", (d2, w2) -> execute("restore"))
          .show())
        .show();
      return;
    }
    String modeDesc = "upstream_221".equals(tier)
      ? "当前 8.0.0.221 将使用上游实测的 OverlayFS 模式，会重启 Android 服务并短暂黑屏。"
      : "当前 8.0.0.224 将使用已实测的 tmpfs+bind 合并模式，仅重启 system_server（不停止 zygote）。";
    new AlertDialog.Builder(this)
      .setTitle("恢复谷歌服务")
      .setMessage(modeDesc + "\n\n若三件套尚未挂载，当前 App 会短暂关闭，请等待约 1–3 分钟后重新打开查看结果；若已是系统应用，则只修复联网与后台配置。请先保存其他应用的工作。")
      .setNegativeButton("取消", null)
      .setPositiveButton("已保存，开始恢复", (d, w) -> execute("restore"))
      .show();
  }

  private String aiPromptText(String report) {
    return "请帮我分析这份「荣耀60 GMS Restore」脱敏诊断日志，判断问题可能出在哪一步，并给出安全的下一步建议。\n"
      + "请在回答中区分：已确定事实、可能原因、建议的下一步；不要建议我刷机、清空数据或关闭系统安全机制，除非有充分理由。\n\n"
      + "请先补全以下信息后再让我继续（这些无法从日志自动获取）：\n"
      + "1. 手机型号/完整系统版本：\n"
      + "2. 临时 Root 工具及版本（GhostLock / KernelSU 等）：\n"
      + "3. 本次点击的按钮（一键恢复 / 检查状态 / 仅修复联网与下载 / 撤销）：\n"
      + "4. 操作后等待了多久，手机是自动重启还是我手动重启：\n"
      + "5. 之前是否装过其他 Google 组件或安装器（用户版 GSF/GMS/Play 商店）：\n"
      + "6. 现在手机是否还能正常使用，是否愿意继续尝试：\n\n"
      + "--- 脱敏诊断日志 ---\n" + report;
  }

  private void exportDiag(boolean aiPrompt) {
    if (busy) return;
    setBusy(true);
    setState("正在收集脱敏诊断日志...");
    work.execute(() -> {
      String report;
      try {
        prepareReadOnly();
        report = root("sh " + BASE + "/restore.sh diag", 25);
      } catch (Exception e) {
        report = "=== Honor 60 GMS Restore 本地基础诊断 (未能执行 Root 诊断) " + APP_VERSION + " ===\n"
          + "model=" + Build.MODEL + " android=" + Build.VERSION.RELEASE + " sdk=" + Build.VERSION.SDK_INT + "\n"
          + "display=" + Build.DISPLAY + "\n"
          + "tier=" + firmwareTier() + "\n"
          + "error=" + e.getMessage() + "\n";
      }
      final String finalReport = report;
      final String finalText = aiPrompt ? aiPromptText(finalReport) : finalReport;
      ui.post(() -> {
        if (dead) return;
        ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm != null) {
          cm.setPrimaryClip(ClipData.newPlainText(aiPrompt ? "honor60-gms-ai-prompt" : "honor60-gms-diag", finalText));
          Toast.makeText(this, aiPrompt
            ? "已复制 AI 求助模板（含脱敏诊断日志），粘贴前请补全空项"
            : "已复制脱敏诊断日志，可直接粘贴反馈", Toast.LENGTH_LONG).show();
        }
        setState(aiPrompt
          ? "已复制 AI 求助模板（含脱敏诊断日志），粘贴前请补全空项；AI 建议仅供参考。"
          : "已复制脱敏诊断日志；反馈时请补充：机型与完整系统版本、临时 Root 工具及版本、本次操作/等待时间/是否自动重启、之前装过哪些 Google 组件。");
        append(finalText);
        setBusy(false);
      });
    });
  }

  private static String quote(String s) { return "'" + s.replace("'", "'\\''") + "'"; }

  private static String guard() {
    return "L=$B/lock-$(cat /proc/sys/kernel/random/boot_id); "
      + "if [ -d \"$L\" ]; then P=$(cat \"$L/pid\" 2>/dev/null || true); "
      + "case \"$P\" in ''|*[!0-9]*) echo '后台任务正在初始化锁，请稍等几秒再试'; exit 2;; esac; "
      + "if kill -0 \"$P\" 2>/dev/null; then echo \"后台任务正在运行中（PID $P），请稍候再点检查状态\"; exit 2; fi; "
      + "rm -f \"$L/pid\"; rmdir \"$L\" || { echo '清理旧锁失败，请重试'; exit 2; }; fi; "
      + "mkdir \"$L\" || { echo '获取锁失败，请稍候重试'; exit 2; }; echo $$ > \"$L/pid\"; trap 'rm -f \"$L/pid\"; rmdir \"$L\"' EXIT; ";
  }

  private String root(String command, int seconds) throws Exception {
    java.lang.Process p = new ProcessBuilder("/system/bin/sh", "-c", "exec /system/bin/su -M -c " + quote(command))
      .redirectErrorStream(true).start();
    ByteArrayOutputStream bytes = new ByteArrayOutputStream();
    Thread reader = new Thread(() -> {
      try (InputStream in = p.getInputStream()) {
        byte[] b = new byte[4096];
        int n;
        while ((n = in.read(b)) != -1) {
          synchronized (bytes) {
            if (bytes.size() < 65536) bytes.write(b, 0, n);
          }
        }
      } catch (IOException ignored) {}
    });
    reader.start();
    if (!p.waitFor(seconds, TimeUnit.SECONDS)) {
      p.destroy();
      throw new IOException("Root 请求或命令超时；请检查 KernelSU 授权。未自动再次执行。");
    }
    reader.join(2000);
    String result;
    synchronized (bytes) { result = bytes.toString("UTF-8"); }
    if (p.exitValue() != 0) throw new IOException("命令未完成（" + p.exitValue() + "）：" + result);
    return result.trim();
  }

  private File asset(String name, String expected) throws Exception {
    File dir = new File(getFilesDir(), "restore");
    if (!dir.exists() && !dir.mkdirs()) throw new IOException("无法创建准备目录");
    File f = new File(dir, name);
    if (f.exists() && hash(f).equals(expected)) return f;
    File temp = new File(dir, name + ".tmp");
    try (InputStream in = getAssets().open(name); OutputStream out = new FileOutputStream(temp)) {
      byte[] b = new byte[1024 * 1024];
      int n;
      long total = 0;
      while ((n = in.read(b)) != -1) {
        out.write(b, 0, n);
        total += n;
        if (total % (32 * 1024 * 1024) < n) {
          setState("正在准备内置文件：" + (total / 1024 / 1024) + " MB");
        }
      }
    }
    if (!hash(temp).equals(expected)) throw new IOException("内置文件校验失败：" + name);
    if (!temp.renameTo(f)) throw new IOException("保存内置文件失败");
    return f;
  }

  private String hash(File f) throws Exception {
    MessageDigest md = MessageDigest.getInstance("SHA-256");
    try (InputStream in = new FileInputStream(f)) {
      byte[] b = new byte[1024 * 1024];
      int n;
      while ((n = in.read(b)) != -1) md.update(b, 0, n);
    }
    StringBuilder s = new StringBuilder();
    for (byte b : md.digest()) s.append(String.format("%02x", b & 255));
    return s.toString();
  }

  private void prepare(boolean payload) throws Exception {
    String id = root("id -u", 35);
    if (!id.equals("0")) throw new IOException("未获得 Root，请先完成提权并在 KernelSU 授权。");
    File script = asset("restore.sh", AssetHashes.SCRIPT);
    File control = asset("control.jar", AssetHashes.CONTROL);
    String setup = "set -eu; B=" + BASE + "; mkdir -p \"$B\"; chown 0:0 \"$B\"; chmod 700 \"$B\"; "
      + guard()
      + "cp " + quote(script.getAbsolutePath()) + " \"$B/restore.sh\"; "
      + "cp " + quote(control.getAbsolutePath()) + " \"$B/control.jar\"; "
      + "chmod 600 \"$B/restore.sh\" \"$B/control.jar\"";
    root(setup, 20);
    if (payload) {
      setState("正在核验安装包；已有缓存时会跳过解压。");
      String version = AssetHashes.PAYLOAD.substring(0, 16);
      if (!root("test -f " + BASE + "/payload." + version + "/.ready && echo ready || echo missing", 10).equals("ready")) {
        File zip = asset("payload.zip", AssetHashes.PAYLOAD);
        File sums = asset("payload.sha256", AssetHashes.SUMS);
        String p = BASE + "/payload." + version;
        root("set -eu; B=" + BASE + "; " + guard()
          + "mkdir -p " + quote(p) + "; /data/adb/ksu/bin/busybox unzip -oq " + quote(zip.getAbsolutePath()) + " -d " + quote(p) + "; "
          + "cp " + quote(sums.getAbsolutePath()) + " \"$B/payload.sha256\"; cd " + quote(p)
          + "; /data/adb/ksu/bin/busybox sha256sum -c \"$B/payload.sha256\" >/dev/null; touch .ready", 180);
      }
      File sums = asset("payload.sha256", AssetHashes.SUMS);
      root("set -eu; cp " + quote(sums.getAbsolutePath()) + " " + BASE + "/payload.sha256; ln -sfn payload." + version + " " + BASE + "/payload", 20);
    }
  }

  private void prepareReadOnly() throws Exception {
    String id = root("id -u", 35);
    if (!id.equals("0")) throw new IOException("未获得 Root，请先完成提权并在 KernelSU 授权。");
    String busyNow = root("B=" + BASE + "; L=$B/lock-$(cat /proc/sys/kernel/random/boot_id); "
      + "if [ -f \"$B/restore.sh\" ] && [ -d \"$L\" ]; then "
      + "P=$(cat \"$L/pid\" 2>/dev/null || true); "
      + "case \"$P\" in ''|*[!0-9]*) echo busy;; *) kill -0 \"$P\" 2>/dev/null && echo busy || echo idle;; esac; "
      + "else echo idle; fi", 15);
    if ("busy".equals(busyNow)) {
      return;
    }
    prepare(false);
  }

  private void execute(String action) {
    if (busy) return;
    setBusy(true);
    setState("正在请求 Root，请留意 KernelSU 授权提示。");
    work.execute(() -> {
      try {
        if (action.equals("status")) {
          prepareReadOnly();
          String s = root("sh " + BASE + "/restore.sh status; "
            + "L=" + BASE + "/lock-$(cat /proc/sys/kernel/random/boot_id); "
            + "if [ -d \"$L\" ]; then P=$(cat \"$L/pid\" 2>/dev/null || true); "
            + "if [ -n \"$P\" ] && kill -0 \"$P\" 2>/dev/null; then "
            + "echo '--- 最新后台日志 ---'; tail -n 10 " + BASE + "/operation.log 2>/dev/null || true; fi; fi", 25);
          setState(s);
          append(s);
          return;
        }
        prepare(action.equals("restore"));
        if (action.equals("restore")) {
          String s = root("sh " + BASE + "/restore.sh check", 45);
          append(s);
        }
        String start = "printf '操作排队中\\n' > " + BASE + "/status; "
          + "/data/adb/ksu/bin/busybox nohup /data/adb/ksu/bin/busybox setsid sh " + BASE + "/restore.sh " + action
          + " > " + BASE + "/operation.log 2>&1 < /dev/null &";
        root(start, 15);
        setState("操作已启动；若界面暂时关闭，请稍后重新打开点击「检查状态」。");
        for (int i = 0; i < 120 && !dead; i++) {
          Thread.sleep(2000);
          String s = root("cat " + BASE + "/status 2>/dev/null; tail -n 10 " + BASE + "/operation.log", 15);
          setState(s);
          if (s.contains("恢复完成；") || s.contains("现有组件已恢复配置") || s.contains("配置已恢复；")
              || s.contains("更改已撤销") || s.contains("配置已撤销；") || s.contains("超时撤销完成")
              || s.contains("失败") || s.contains("未完成") || s.contains("停止操作") || s.contains("不足")) {
            append(s);
            break;
          }
        }
      } catch (Exception e) {
        setState("未完成：" + e.getMessage());
        append(e.toString());
      } finally {
        setBusy(false);
      }
    });
  }

  @Override
  protected void onDestroy() {
    dead = true;
    ui.removeCallbacksAndMessages(null);
    work.shutdown();
    super.onDestroy();
  }
}
