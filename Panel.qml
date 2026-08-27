import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "UsageModel.js" as UsageModel

Panel {
  id: root
  moduleName: "omarchy.agents"
  ipcTarget: "omarchy.agents"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property color warning: "#e0af68"
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color surface: Color.popups.background
  readonly property color track: Style.selectedFillFor(foreground, Color.accent)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var providers: usage.enabledProviders
  readonly property var overview: usage.overview
  readonly property string overviewId: "__overview"
  // The selection follows a stable view id. A provider whose first scan lands
  // while the panel is open cannot shift the list underneath the reader.
  property string selectedViewId: overviewId
  readonly property var viewOptions: {
    var out = [{ value: overviewId, label: "All", logoSource: "", tooltip: "", statusLevel: 0 }]
    for (var i = 0; i < providers.length; i++) {
      var item = providers[i]
      var alertText = providerAlertText(item)
      var tooltip = fullAccountName(item) || String(item.providerName || "")
      out.push({
        value: item.providerId,
        label: shortAccountName(item),
        logoSource: accountLogoSource(item),
        tooltip: tooltip + (alertText === "" ? "" : " · " + alertText),
        statusLevel: providerStatus(item)
      })
    }
    return out
  }
  readonly property int viewIndex: {
    for (var i = 0; i < viewOptions.length; i++)
      if (viewOptions[i].value === selectedViewId) return i
    return 0
  }
  readonly property bool overviewSelected: viewIndex === 0
  readonly property int providerIndex: {
    for (var i = 0; i < providers.length; i++)
      if (providers[i].providerId === selectedViewId) return i
    return -1
  }
  readonly property var provider: providerIndex >= 0 ? providers[providerIndex] : null
  readonly property var usageSource: overviewSelected ? overview : provider

  property bool cursorActive: false
  property bool resetConfirmOpen: false
  property string chartPeriod: "week"

  readonly property var chartPeriods: [
    { value: "week", label: "WEEK" },
    { value: "month", label: "MONTH" },
    { value: "year", label: "YEAR" }
  ]

  // Countdowns and "updated" read this instead of Date.now() so the
  // panel keeps telling the truth while it sits open.
  property double nowMs: Date.now()

  readonly property var limits: limitWindows(provider)
  readonly property var models: overviewSelected ? (overview.models || []) : modelRows(provider)
  readonly property var headline: bindingWindow(provider)
  readonly property var balance: provider ? (provider.balance || null) : null
  readonly property int resetCreditsAvailable: provider
    ? Number(provider.resetCreditsAvailable)
    : -1
  readonly property bool resetCreditSelectable: !!provider && provider.resetCreditSelectable === true
  readonly property double resetCreditExpiresAt: provider
    ? Number(provider.resetCreditExpiresAt)
    : -1
  readonly property int balanceStatusLevel: !!balance && balance.funded > 0
    ? UsageModel.accountStatus(-1, balance.remaining / balance.funded)
    : 0
  // The toolbar always reports the full account set. The selected account is
  // identified separately by its button color and selection box.
  readonly property int toolbarStatusLevel: providersStatusLevel()
  readonly property int warningProviderCount: providersAtStatus(1)
  readonly property int criticalProviderCount: providersAtStatus(2)
  readonly property color toolbarStatusColor: statusColor(toolbarStatusLevel)
  readonly property real openPanelIndicatorWidth: Style.bar.iconCanvas

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  function machineAccount(item) {
    if (!item) return null
    var id = String(item.providerId || "")
    var providerId = ""
    var providerName = ""
    if (id === "claude" || id.indexOf("claude-") === 0) {
      providerId = "claude"
      providerName = "Claude"
    } else if (id === "codex" || id.indexOf("codex-") === 0) {
      providerId = "codex"
      providerName = "Codex"
    } else {
      return null
    }
    var host = String(item.accountName || "")
    if (host === "" && id.indexOf(providerId + "-") === 0)
      host = id.substring(providerId.length + 1)
    if (host === "") host = "Local"
    return {
      host: host.charAt(0).toUpperCase() + host.substring(1),
      providerId: providerId,
      providerName: providerName
    }
  }

  function shortAccountName(item) {
    if (!item) return "Account"
    var id = String(item.providerId || "")
    var account = machineAccount(item)
    if (account) return account.host
    return String(item.accountName || item.providerName || id)
  }

  function providerBrand(item) {
    var account = machineAccount(item)
    if (account) return account
    var id = String(item ? item.providerId || "" : "")
    if (id === "fireworks")
      return { host: "", providerId: "fireworks", providerName: "Fireworks" }
    return null
  }

  function accountLogoSource(item) {
    var brand = providerBrand(item)
    if (!brand) return ""
    var lightSurface = colorLuminance(surface) >= 0.5
    var asset = brand.providerId === "codex" && lightSurface ? "codex-light.svg" : brand.providerId + ".svg"
    return Qt.resolvedUrl("assets/" + asset)
  }

  function fullAccountName(item) {
    var account = machineAccount(item)
    return account ? account.host + " (" + account.providerName + ")" : ""
  }

  function selectView(index) {
    if (viewOptions.length === 0) return
    var wrapped = ((index % viewOptions.length) + viewOptions.length) % viewOptions.length
    selectedViewId = viewOptions[wrapped].value
  }

  function selectViewId(id) {
    for (var i = 0; i < viewOptions.length; i++) {
      if (viewOptions[i].value === id) {
        selectedViewId = id
        return
      }
    }
    selectedViewId = overviewId
  }

  function nextProvider() {
    cursorActive = true
    selectView(viewIndex + 1)
  }

  function providerStatus(candidate) {
    if (!candidate) return 0
    var window = bindingWindow(candidate)
    var candidateBalance = candidate.balance || null
    var balanceRatio = candidateBalance && candidateBalance.funded > 0
      ? candidateBalance.remaining / candidateBalance.funded
      : -1
    return UsageModel.accountStatus(window ? window.percent : -1, balanceRatio)
  }

  function statusColor(level) {
    if (level >= 2) return urgent
    if (level >= 1) return warning
    return foreground
  }

  function providerAlertText(candidate) {
    if (!candidate) return ""
    var window = bindingWindow(candidate)
    if (window && window.percent >= 0.75)
      return Math.round(window.percent * 100) + "% used"
    var candidateBalance = candidate.balance || null
    if (candidateBalance && candidateBalance.funded > 0
        && candidateBalance.remaining / candidateBalance.funded <= 0.25)
      return Math.round(candidateBalance.remaining / candidateBalance.funded * 100) + "% balance left"
    return ""
  }

  function providersStatusLevel() {
    var level = 0
    for (var i = 0; i < providers.length; i++)
      level = Math.max(level, providerStatus(providers[i]))
    return level
  }

  function providersAtStatus(level) {
    var count = 0
    for (var i = 0; i < providers.length; i++)
      if (providerStatus(providers[i]) === level) count++
    return count
  }

  function refreshNow() {
    usage.refreshAll(true)
  }

  function formatResetExpiry(seconds) {
    var date = new Date(Number(seconds) * 1000)
    if (isNaN(date.getTime())) return "Unavailable"
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return months[date.getMonth()] + " " + date.getDate() + ", " + date.getFullYear()
  }

  function requestCodexReset() {
    if (!resetCreditSelectable || usage.resetting) return
    resetConfirm.selectedIndex = 1
    resetConfirmOpen = true
    Qt.callLater(function() { resetConfirm.forceActiveFocus() })
  }

  function cancelCodexReset() {
    resetConfirmOpen = false
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function confirmCodexReset() {
    resetConfirmOpen = false
    usage.consumeCodexReset()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function launchAgent() {
    if (root.bar) root.bar.run("omarchy-agent --pick")
    root.close()
  }

  // ---------------------------------------------------------------- limits
  //
  // Both providers report the same two shapes: a short rolling session window
  // and a long weekly one. Everything below normalizes them into one record so
  // the meters and the hero speak a single language.

  // Claude spells its windows out ("Session (5-hour)"), Codex abbreviates
  // them ("5h window", "30m window"). Both have to land on the same record.
  function windowIsLong(text) {
    return text.indexOf("week") >= 0 || text.indexOf("7-day") >= 0 || text.indexOf("seven") >= 0
      || text.indexOf("month") >= 0 || text.indexOf("30-day") >= 0
  }

  function windowSpanMs(label) {
    var text = String(label || "").toLowerCase()
    if (text.indexOf("month") >= 0 || text.indexOf("30-day") >= 0) return 30 * 24 * 3600 * 1000
    if (windowIsLong(text)) return 7 * 24 * 3600 * 1000
    var hours = text.match(/(\d+)\s*-?\s*h(?:our)?\b/)
    if (hours) return Number(hours[1]) * 3600 * 1000
    var minutes = text.match(/(\d+)\s*-?\s*m(?:in(?:ute)?s?)?\b/)
    if (minutes) return Number(minutes[1]) * 60 * 1000
    return 0
  }

  function windowTitle(label) {
    var text = String(label || "").toLowerCase()
    if (text.indexOf("month") >= 0) return "Monthly"
    if (windowIsLong(text)) return "Weekly"
    if (text.indexOf("session") >= 0 || windowSpanMs(label) > 0) return "Session"
    var plain = String(label || "").replace(/\s*\(.*\)\s*/, "").trim()
    return plain === "" ? "Limit" : plain
  }

  // A collector that already knows which window a limit belongs to says so,
  // and that beats reading it back out of the label: a model-scoped limit is
  // titled after its model, and a name like "Opus 5 (1M context)" would parse
  // as a one-minute window.
  function limitWindow(label, percent, resetAt, title) {
    return {
      title: String(title || "") !== "" ? String(title) : windowTitle(label),
      percent: Number(percent),
      resetAt: String(resetAt || "")
    }
  }

  function limitWindows(p) {
    if (!p) return []
    var out = []
    var list = p.limits || []
    for (var i = 0; i < list.length; i++) {
      var entry = list[i] || {}
      var percent = Number(entry.percent)
      if (percent >= 0) out.push(limitWindow(entry.label, percent, entry.resetsAt, entry.title))
    }
    return out
  }

  // The window that decides how much room is left — the fullest one, since
  // that is what stops the next prompt.
  function bindingWindow(p) {
    var windows = limitWindows(p)
    var best = null
    for (var i = 0; i < windows.length; i++) {
      if (!best || windows[i].percent > best.percent) best = windows[i]
    }
    return best
  }

  function resetMsFor(w) {
    if (!w || w.resetAt === "") return -1
    var ms = new Date(w.resetAt).getTime()
    return isFinite(ms) ? ms - root.nowMs : -1
  }

  function formatDuration(ms) {
    if (!(ms > 0)) return "now"
    var minutes = Math.floor(ms / 60000)
    var hours = Math.floor(minutes / 60)
    var days = Math.floor(hours / 24)
    if (days > 0) return days + "d " + (hours % 24) + "h"
    if (hours > 0) return hours + "h " + (minutes % 60) + "m"
    return Math.max(1, minutes) + "m"
  }

  // ---------------------------------------------------------------- balance
  //
  // Prepaid agents report a credit ledger instead of rate-limit windows: the
  // record's balance object carries remaining, funded, and spent amounts.

  function currencyPrefix(currency) {
    var code = String(currency || "USD").toUpperCase()
    if (code === "USD") return "$"
    if (code === "EUR") return "€"
    if (code === "GBP") return "£"
    return code + " "
  }

  function formatMoney(value, currency) {
    var amount = Number(value)
    if (!isFinite(amount)) amount = 0
    return currencyPrefix(currency) + amount.toFixed(2)
  }

  function balanceDetailText(b) {
    if (!b || !(b.funded > 0)) return ""
    var text = formatMoney(b.spent, b.currency) + " spent of " + formatMoney(b.funded, b.currency) + " funded"
    if (b.estimated) text += " · estimated"
    return text
  }

  // ---------------------------------------------------------------- content

  // The plan you pay for, under the name of the tool it pays for. Limits live
  // in their own section; the hero just says what this is.
  function heroMeta(p) {
    if (!p) return ""
    if (String(p.usageStatusText || "") !== "") return p.usageStatusText
    var tier = String(p.tierLabel || "")
    if (tier === "") return "Subscription"
    return tier.charAt(0).toUpperCase() + tier.slice(1)
  }

  function plural(count, singular) {
    return count + " " + singular + (count === 1 ? "" : "s")
  }

  function overviewMeta() {
    return "All recorded · " + plural(Number(overview.companyCount || 0), "company")
      + " · " + plural(Number(overview.accountCount || 0), "account")
  }

  function formatPercent(value) {
    var percent = Number(value || 0) * 100
    if (percent > 0 && percent < 0.1) return "<0.1%"
    return percent.toFixed(percent >= 10 ? 0 : 1) + "%"
  }

  // Local calendar date, recomputed from nowMs so a panel left open across
  // midnight moves the "Today" row with the clock.
  function todayDate() {
    var now = new Date(root.nowMs)
    return now.getFullYear()
      + "-" + String(now.getMonth() + 1).padStart(2, "0")
      + "-" + String(now.getDate()).padStart(2, "0")
  }

  function dayName(date) {
    var parsed = new Date(String(date || "") + "T00:00:00")
    if (isNaN(parsed.getTime())) return String(date || "")
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][parsed.getDay()]
  }

  function dayLabel(date, today) {
    if (today) return "Today"
    return dayName(date)
  }

  function dayTooltip(day, today) {
    if (!day) return ""
    var parsed = new Date(String(day.date) + "T00:00:00")
    var label = String(day.tooltipLabel || "")
    if (label === "")
      label = isNaN(parsed.getTime())
        ? String(day.date)
        : dayName(day.date) + " " + (parsed.getMonth() + 1) + "/" + parsed.getDate()
    var text = label + " · " + usage.formatTokenCount(Number(day.messageCount || 0)) + " tokens"
    // Prompt and session counts only exist for today, so they ride along here
    // instead of taking a section of their own. Billing-API agents never
    // count prompts, and "0 prompts" would read as a quiet day, not a gap.
    if (today && provider && provider.hasPromptStats !== false)
      text += " · " + Number(provider.todayPrompts || 0) + " prompts · "
        + Number(provider.todaySessions || 0) + " sessions"
    return text
  }

  function chartPeak(p) {
    var days = chartRows(p)
    var peak = 0
    for (var i = 0; i < days.length; i++) peak = Math.max(peak, Number(days[i].messageCount || 0))
    return peak
  }

  function chartRows(p) {
    var days = p ? (p.recentDays || []) : []
    if (!overviewSelected || chartPeriod === "week")
      return days.slice(Math.max(0, days.length - UsageModel.weekDays()))
    if (chartPeriod === "month")
      return days.slice(Math.max(0, days.length - UsageModel.monthDays()))
    return yearlyRows(days)
  }

  // Calendar-aligned window starts (local): week from the most recent
  // Sunday, month from the 1st, year from January 1. Returned as a
  // YYYY-MM-DD string so it compares directly against recentDays dates.
  function periodStartDate(period) {
    var now = new Date(root.nowMs)
    if (period === "month")
      return now.getFullYear() + "-" + String(now.getMonth() + 1).padStart(2, "0") + "-01"
    if (period === "year")
      return now.getFullYear() + "-01-01"
    var sunday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - now.getDay())
    return sunday.getFullYear()
      + "-" + String(sunday.getMonth() + 1).padStart(2, "0")
      + "-" + String(sunday.getDate()).padStart(2, "0")
  }

  function periodTotalFor(period) {
    var days = usageSource ? (usageSource.recentDays || []) : []
    var start = periodStartDate(period)
    var sum = 0
    for (var i = 0; i < days.length; i++) {
      var day = days[i] || {}
      if (String(day.date || "") >= start) sum += Number(day.messageCount || 0)
    }
    return sum
  }

  function yearlyRows(days) {
    var monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    var fullMonthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    var today = new Date()
    var rows = []
    var byMonth = {}
    for (var offset = 11; offset >= 0; offset--) {
      var month = new Date(today.getFullYear(), today.getMonth() - offset, 1)
      var key = month.getFullYear() + "-" + String(month.getMonth() + 1).padStart(2, "0")
      var row = {
        date: key + "-01",
        label: monthNames[month.getMonth()],
        tooltipLabel: fullMonthNames[month.getMonth()] + " " + month.getFullYear(),
        messageCount: 0,
        current: offset === 0
      }
      rows.push(row)
      byMonth[key] = row
    }
    for (var i = 0; i < days.length; i++) {
      var day = days[i] || {}
      var row = byMonth[String(day.date || "").slice(0, 7)]
      if (row) row.messageCount += Number(day.messageCount || 0)
    }
    return rows
  }

  function coverageSuffix(dayCount) {
    var available = Math.min(Number(overview.historyDays || 0), dayCount)
    return available < dayCount
      ? " " + available + " of " + dayCount + " days are available while history builds."
      : ""
  }

  function chartCoverageText() {
    var expected = chartPeriod === "week"
      ? UsageModel.weekDays()
      : chartPeriod === "month"
      ? UsageModel.monthDays()
      : yearWindowDays()
    var available = Math.min(Number(overview.historyDays || 0), expected)
    return available < expected
      ? "History available: " + available + " of " + expected + " days"
      : ""
  }

  function yearWindowDays() {
    var today = new Date()
    var firstMonth = new Date(today.getFullYear(), today.getMonth() - 11, 1)
    var todayUtc = Date.UTC(today.getFullYear(), today.getMonth(), today.getDate())
    var firstMonthUtc = Date.UTC(firstMonth.getFullYear(), firstMonth.getMonth(), 1)
    return Math.floor((todayUtc - firstMonthUtc) / (24 * 60 * 60 * 1000)) + 1
  }

  function modelRows(p) {
    var usageByModel = p ? (p.modelUsage || {}) : {}
    var rows = []
    for (var id in usageByModel) {
      var bucket = usageByModel[id] || {}
      var input = Number(bucket.inputTokens || 0)
      var output = Number(bucket.outputTokens || 0)
      var cacheRead = Number(bucket.cacheReadInputTokens || 0)
      var cacheWrite = Number(bucket.cacheCreationInputTokens || 0)
      rows.push({
        modelId: id,
        name: usage.friendlyModelName(id),
        total: input + output + cacheRead + cacheWrite,
        input: input,
        output: output,
        cacheRead: cacheRead,
        cacheWrite: cacheWrite
      })
    }
    rows.sort(function(a, b) { return b.total - a.total })
    return rows.slice(0, 4)
  }

  function modelTooltip(row) {
    if (!row) return ""
    var prefix = row.companyName ? row.companyName + " · " : ""
    return prefix + "In " + usage.formatTokenCount(row.input)
      + " · out " + usage.formatTokenCount(row.output)
      + " · cache read " + usage.formatTokenCount(row.cacheRead)
      + " · cache write " + usage.formatTokenCount(row.cacheWrite)
  }

  // Only speaks up when the numbers cover more than this machine.
  function footerText() {
    if (usage.syncStatusText !== "") return usage.syncStatusText
    if (overviewSelected) return "All recorded totals · source coverage varies by collector"
    if (provider && provider.syncEnabled && provider.syncDeviceCount > 0)
      return "Merged from " + provider.syncDeviceCount + " device" + (provider.syncDeviceCount === 1 ? "" : "s")
    return ""
  }

  // Agents that ship a white mark carry an `assets/<id>-light.svg` twin for
  // light surfaces; marks that work on both (Claude's brand-orange) ship one
  // file. The luminance check decides which candidate to try first.
  function colorChannelLuminance(value) {
    var channel = Number(value)
    if (!isFinite(channel)) return 0
    return channel <= 0.03928 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
  }

  function colorLuminance(color) {
    return 0.2126 * colorChannelLuminance(color.r)
      + 0.7152 * colorChannelLuminance(color.g)
      + 0.0722 * colorChannelLuminance(color.b)
  }

  // Marks resolve by convention, so a new agent's data file needs nothing
  // from this panel: assets/<id>.svg if it ships one, the module's bar glyph
  // if it doesn't.
  function iconCandidatesForProvider(p, surfaceColor) {
    if (!p) return []
    var candidates = []
    if (colorLuminance(surfaceColor || Color.background) >= 0.5)
      candidates.push(Qt.resolvedUrl("assets/" + p.providerId + "-light.svg"))
    candidates.push(Qt.resolvedUrl("assets/" + p.providerId + ".svg"))
    return candidates
  }

  // Nothing to report, nothing in the bar: Bar.qml collapses a slot whose item
  // is invisible, so the icon appears the moment the first scan finds usage and
  // stays away entirely on a machine that has never run either CLI.
  visible: providers.length > 0
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onProvidersChanged: {
    var valid = selectedViewId === overviewId
    for (var i = 0; i < providers.length; i++)
      if (providers[i].providerId === selectedViewId) valid = true
    if (!valid) selectedViewId = overviewId
  }
  onViewIndexChanged: if (panelFlick) panelFlick.contentY = 0
  onOpenedChanged: if (opened) {
    resetConfirmOpen = false
    cursorActive = false
    nowMs = Date.now()
    if (panelFlick) panelFlick.contentY = 0
    usage.refreshLimits()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Main {
    id: usage
    settings: root.settings
  }

  // Cheap enough to keep running: it only re-evaluates text bindings, and a
  // stale "resets in 2h" on a panel that is open is worse than a timer.
  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refreshNow(); return "ok" }
    // Only one per-monitor instance claims this IPC target, so route the way
    // shell toggle does: the open copy first, else the focused monitor's.
    // Closed, the hotkey opens the panel instead of cycling invisibly.
    function next(): string {
      var item = root.bar && typeof root.bar.findPanelWidget === "function"
        ? root.bar.findPanelWidget(root.moduleName) : null
      var target = item && typeof item.nextProvider === "function" ? item : root
      if (target.opened) target.nextProvider()
      else target.open()
      return "ok"
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󱚣"
    active: root.toolbarStatusLevel > 0
    activeColor: root.toolbarStatusColor
    iconComponent: Component {
      Item {
        anchors.fill: parent

        OpticalGlyph {
          anchors.fill: parent
          text: button.text
          color: root.toolbarStatusColor
          fontFamily: root.fontFamily
          fontSize: Style.bar.iconFont
        }

        Text {
          visible: root.warningProviderCount > 0
          text: String(root.warningProviderCount)
          color: root.warning
          font.family: root.fontFamily
          font.pixelSize: Math.max(6, Math.round(Style.font.caption * 0.7))
          font.bold: true
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.leftMargin: -Style.space(1)
          anchors.topMargin: -Style.space(2)
        }

        Text {
          visible: root.criticalProviderCount > 0
          text: String(root.criticalProviderCount)
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Math.max(6, Math.round(Style.font.caption * 0.7))
          font.bold: true
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.rightMargin: -Style.space(1)
          anchors.topMargin: -Style.space(2)
        }
      }
    }
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.launchAgent()
      else if (buttonCode === Qt.MiddleButton) root.selectView(root.viewIndex + 1)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    // No fixed cap: this is a dashboard, and the whole point is reading
    // limits and history without scrolling. The panel grows to fit its
    // content; only the screen height limits it.
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.resetConfirmOpen

      onMoveRequested: function(dx, dy) {
        if (dx !== 0) {
          root.cursorActive = true
          root.selectView(root.viewIndex + dx)
        }
        if (dy !== 0)
          panelFlick.contentY = root.clamp(panelFlick.contentY + dy * Style.space(56), 0,
                                           Math.max(0, panelFlick.contentHeight - panelFlick.height))
      }
      onActivateRequested: root.refreshNow()
      onCloseRequested: root.close()
      onTabRequested: function(direction) {
        root.cursorActive = true
        root.selectView(root.viewIndex + direction)
      }
      onTextKey: function(t) { if (t === "r" || t === "R") root.refreshNow() }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        // Sub-pixel slop: fittedContentHeight rounds the card height, so on a
        // fractional-scale display the viewport can end up a fraction of a
        // pixel shorter than the content. That is not overflow worth a
        // scrollbar or a wheel that nudges the content around.
        readonly property bool overflows: contentHeight > height + 1
        interactive: overflows
        ScrollBar.vertical: ScrollBar {
          policy: panelFlick.overflows ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(12)

          // ---------- Hero: provider mark · name · plan ----------
          PanelHero {
            id: hero
            visible: root.providers.length > 0
            width: parent.width
            title: root.overviewSelected ? "All usage" : (root.provider ? root.provider.providerName : "")
            meta: root.overviewSelected ? root.overviewMeta() : root.heroMeta(root.provider)
            foreground: root.foreground
            fontFamily: root.fontFamily

            trailingControl: Component {
              Button {
                iconText: "󰑐"
                tooltipText: usage.refreshing ? "Reconnecting all accounts…" : "Reconnect all accounts"
                horizontalPadding: Style.spacing.controlGap
                verticalPadding: Style.spacing.labelGap
                iconSpinning: usage.refreshing
                enabled: !usage.refreshing
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.refreshNow()
              }
            }

            iconComponent: Component {
              Item {
                id: heroMark
                property var candidates: root.overviewSelected ? [] : root.iconCandidatesForProvider(root.provider, root.surface)
                // Provider objects are rebuilt on every refresh, which churns the
                // array's identity without changing its content. Restart the fallback
                // walk only when the URLs change: re-pointing source at a URL whose
                // load already failed emits no statusChanged, so an identity-only
                // reset would strand the walker on a missing -light twin.
                property string candidatesKey: candidates.join("\n")
                property int candidateIndex: 0
                onCandidatesKeyChanged: candidateIndex = 0

                width: Style.font.display
                height: Style.font.display

                Image {
                  id: heroMarkImage
                  anchors.fill: parent
                  source: heroMark.candidateIndex < heroMark.candidates.length ? heroMark.candidates[heroMark.candidateIndex] : ""
                  sourceSize.width: Style.font.display * 2
                  sourceSize.height: Style.font.display * 2
                  fillMode: Image.PreserveAspectFit
                  // Advancing source from inside its own status change trips the
                  // binding-loop detector; defer the step one tick.
                  onStatusChanged: if (status === Image.Error && heroMark.candidateIndex < heroMark.candidates.length)
                    Qt.callLater(function() { heroMark.candidateIndex++ })
                }

                Text {
                  anchors.centerIn: parent
                  visible: heroMarkImage.status !== Image.Ready
                  text: button.text
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.display
                }
              }
            }
          }

          Text {
            visible: root.providers.length === 0
            width: parent.width
            topPadding: Style.space(24)
            text: "No AI coding subscriptions found.\nAgents show up here once you've used them."
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          // ---------- View switch ----------
          Row {
            id: viewSwitch
            visible: root.providers.length > 0
            width: parent.width
            spacing: Style.spacing.md

            readonly property real cellWidth: root.viewOptions.length > 0
              ? (width - spacing * (root.viewOptions.length - 1)) / root.viewOptions.length
              : 0

            Repeater {
              model: root.viewOptions

              AccountViewButton {
                required property var modelData
                required property int index

                width: viewSwitch.cellWidth
                label: modelData.label
                logoSource: modelData.logoSource
                tooltipText: modelData.tooltip
                statusLevel: modelData.statusLevel
                selected: index === root.viewIndex
                hasCursor: root.cursorActive && index === root.viewIndex
                bordered: true
                foreground: root.statusColor(modelData.statusLevel)
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                verticalPadding: Style.spacing.controlPaddingY
                onClicked: {
                  root.cursorActive = true
                  root.selectView(index)
                }
                onHovered: function(isHovered) { if (isHovered) root.cursorActive = true }
              }
            }
          }

          PanelSeparator {
            visible: root.overviewSelected
            foreground: root.foreground
          }

          Grid {
            id: overviewStats
            visible: root.overviewSelected
            width: parent.width
            columns: 2
            columnSpacing: Style.spacing.md
            rowSpacing: Style.spacing.md

            readonly property real cellWidth: (width - columnSpacing) / 2

            OverviewStat {
              width: overviewStats.cellWidth
              label: "TODAY"
              value: usage.formatTokenCount(Number(root.overview.todayTokens || 0))
              help: "Tokens recorded today across all companies and accounts."
            }

            OverviewStat {
              width: overviewStats.cellWidth
              label: "ALL RECORDED"
              value: usage.formatTokenCount(Number(root.overview.totalTokens || 0))
              help: "Input, output, and cache tokens in the available collector history. Coverage varies by collector."
            }

            OverviewStat {
              width: overviewStats.cellWidth
              label: "WEEKLY DAILY AVG"
              value: usage.formatTokenCount(Number(root.overview.weeklyDailyAverageTokens || 0))
              help: "Average tokens per available day across the last 7 calendar days."
                + root.coverageSuffix(UsageModel.weekDays())
            }

            OverviewStat {
              width: overviewStats.cellWidth
              label: "MONTHLY DAILY AVG"
              value: usage.formatTokenCount(Number(root.overview.monthlyDailyAverageTokens || 0))
              help: "Average tokens per available day across the last 30 calendar days."
                + root.coverageSuffix(UsageModel.monthDays())
            }
          }

          // ---------- Status ----------
          BorderSurface {
            visible: !!root.provider && String(root.provider.usageStatusText || "") !== ""
            width: parent.width
            implicitHeight: statusText.implicitHeight + Style.spacing.xl * 2
            color: root.alpha(root.urgent, 0.10)
            borderSpec: Border.flat(root.alpha(root.urgent, 0.35), 1)
            radius: Style.cornerRadius

            Text {
              id: statusText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              text: root.provider ? String(root.provider.authHelpText || "") : ""
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ---------- Balance / limits ----------
          PanelSeparator {
            visible: balanceSection.visible || limitsSection.visible
            foreground: root.foreground
          }

          Column {
            id: balanceSection
            visible: !!root.balance
            width: parent.width
            spacing: Style.space(10)

            // The meter shows what is left, not what is used: a prepaid
            // account drains toward empty rather than filling toward a cap.
            readonly property real ratio: root.balance && root.balance.funded > 0
              ? root.clamp(root.balance.remaining / root.balance.funded, 0, 1)
              : -1

            PanelSectionHeader {
              width: parent.width
              text: "BALANCE"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(balanceLabel.implicitHeight, balanceValue.implicitHeight)

              Text {
                id: balanceLabel
                text: "Prepaid credits"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: balanceValue
                text: root.balance ? root.formatMoney(root.balance.remaining, root.balance.currency) : ""
                color: root.statusColor(root.balanceStatusLevel)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Meter {
              visible: balanceSection.ratio >= 0
              width: parent.width
              value: balanceSection.ratio
              statusLevel: root.balanceStatusLevel
            }

            Text {
              visible: text !== ""
              width: parent.width
              text: root.balanceDetailText(root.balance)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Column {
            id: limitsSection
            visible: root.limits.length > 0 || root.resetCreditsAvailable >= 0
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: "LIMITS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.limits

              LimitRow {
                required property var modelData
                width: limitsSection.width
                window: modelData
              }
            }

            Item {
              visible: root.resetCreditsAvailable >= 0
              width: parent.width
              implicitHeight: Math.max(resetCreditsLabel.implicitHeight, resetCreditsActions.implicitHeight)

              Text {
                id: resetCreditsLabel
                text: "Resets available"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Row {
                id: resetCreditsActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Text {
                  id: resetCreditsValue
                  text: root.resetCreditsAvailable >= 0 ? String(root.resetCreditsAvailable) : ""
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }

                Button {
                  visible: root.resetCreditsAvailable > 0
                  text: "Use"
                  tooltipText: root.resetCreditSelectable
                    ? "Use the soonest-expiring reset"
                    : "Reset expiry details unavailable"
                  enabled: root.resetCreditSelectable && !usage.resetting
                  iconText: usage.resetting ? "󰑐" : ""
                  iconSpinning: usage.resetting
                  bordered: true
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(3)
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  onClicked: root.requestCodexReset()
                }
              }
            }

            Item {
              visible: root.resetCreditsAvailable > 0
              width: parent.width
              implicitHeight: Math.max(resetExpiryLabel.implicitHeight, resetExpiryValue.implicitHeight)

              Text {
                id: resetExpiryLabel
                text: "Soonest expiry"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: resetExpiryValue
                text: root.resetCreditExpiresAt > 0
                  ? root.formatResetExpiry(root.resetCreditExpiresAt)
                  : "Unavailable"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Text {
              visible: usage.resetting || usage.resetStatusText !== ""
              width: parent.width
              text: usage.resetting ? "Using reset…" : usage.resetStatusText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignRight
            }
          }

          // ---------- Usage ----------
          PanelSeparator {
            visible: usageSection.visible
            foreground: root.foreground
          }

          Column {
            id: usageSection
            visible: !!root.usageSource && root.usageSource.recentDays
              && root.usageSource.recentDays.length > 0
              && (!root.overviewSelected || Number(root.overview.totalTokens || 0) > 0)
            width: parent.width
            spacing: Style.spacing.md

            readonly property var days: root.chartRows(root.usageSource)
            readonly property real peak: Math.max(1, root.chartPeak(root.usageSource))

            Row {
              id: chartPeriodSwitch
              visible: root.overviewSelected
              width: parent.width
              spacing: Style.spacing.md

              readonly property real cellWidth: (width - spacing * (root.chartPeriods.length - 1))
                / root.chartPeriods.length

              Repeater {
                model: root.chartPeriods

                Button {
                  id: periodButton
                  required property var modelData

                  width: chartPeriodSwitch.cellWidth
                  text: ""
                  selected: root.chartPeriod === modelData.value
                  bordered: true
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  horizontalPadding: Style.spacing.md
                  verticalPadding: Style.spacing.sm
                  implicitHeight: periodContent.implicitHeight + verticalPadding * 2
                    + _reservedBorderTop + _reservedBorderBottom
                  onClicked: root.chartPeriod = modelData.value

                  readonly property color contentColor: selected
                    ? Style.selectedStateColor(foreground, accent)
                    : foreground

                  Column {
                    id: periodContent
                    anchors.centerIn: parent
                    spacing: Style.space(3)

                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      text: periodButton.modelData.label
                      color: periodButton.contentColor
                      font.family: periodButton.fontFamily
                      font.pixelSize: periodButton.fontSize
                      font.bold: periodButton.selected
                    }

                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      text: usage.formatTokenCount(root.periodTotalFor(periodButton.modelData.value))
                      color: periodButton.contentColor
                      font.family: periodButton.fontFamily
                      font.pixelSize: Style.font.title
                      font.bold: true
                    }
                  }
                }
              }
            }

            Text {
              visible: root.overviewSelected && root.chartCoverageText() !== ""
              width: parent.width
              text: root.chartCoverageText()
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignHCenter
            }

            PanelSectionHeader {
              width: parent.width
              text: root.overviewSelected && root.chartPeriod === "year"
                ? "TOKENS BY MONTH"
                : "TOKENS BY DAY"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: usageSection.days

              DayRow {
                required property var modelData
                required property int index

                width: usageSection.width
                day: modelData
                ratio: Number(modelData.messageCount || 0) / usageSection.peak
                // By date, not by position: the Claude stats-cache fallback can
                // hand us a window that stops short of today.
                today: modelData.current === true
                  || String(modelData.date || "") === root.todayDate()
              }
            }
          }

          // ---------- Companies ----------
          PanelSeparator {
            visible: companySection.visible
            foreground: root.foreground
          }

          Column {
            id: companySection
            visible: root.overviewSelected && root.overview.companies
              && root.overview.companies.length > 0
            width: parent.width
            spacing: Style.spacing.md

            PanelSectionHeader {
              width: parent.width
              text: "USAGE BY COMPANY"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.overview.companies || []

              CompanyRow {
                required property var modelData
                width: companySection.width
                row: modelData
              }
            }
          }

          // ---------- Models ----------
          PanelSeparator {
            visible: modelSection.visible
            foreground: root.foreground
          }

          Column {
            id: modelSection
            visible: root.models.length > 0
            width: parent.width
            spacing: Style.spacing.md

            PanelSectionHeader {
              width: parent.width
              text: root.overviewSelected ? "MODEL RANKING" : "TOKENS BY MODEL"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.models

              ModelRow {
                required property var modelData
                width: modelSection.width
                row: modelData
                // Scaled to the heaviest model, so the top row is always full —
                // the same scale-to-peak the weekly chart uses for its busiest day.
                share: modelData.total / Math.max(1, root.models[0].total)
              }
            }
          }

          Text {
            visible: text !== ""
            width: parent.width
            topPadding: Style.space(2)
            text: root.footerText()
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
          }
        }
      }

      ConfirmDialog {
        id: resetConfirm
        anchors.fill: parent
        z: 20
        opened: root.resetConfirmOpen
        focus: opened
        message: "Use the reset that expires on " + root.formatResetExpiry(root.resetCreditExpiresAt) + "?"
        confirmText: "Use reset"
        background: root.surface
        foreground: root.foreground
        fontFamily: root.fontFamily
        onOpenedChanged: if (opened) Qt.callLater(function() { resetConfirm.forceActiveFocus() })
        Keys.onPressed: function(event) {
          if (resetConfirm.handleKey(event)) event.accepted = true
        }
        onCanceled: root.cancelCodexReset()
        onConfirmed: root.confirmCodexReset()
      }
    }
  }

  component AccountViewButton: Button {
    id: accountViewButton
    property string label: ""
    property url logoSource: ""
    property int statusLevel: 0

    text: ""
    implicitHeight: accountViewContent.implicitHeight + verticalPadding * 2
      + _reservedBorderTop + _reservedBorderBottom

    Row {
      id: accountViewContent
      anchors.centerIn: parent
      spacing: accountLogo.visible ? Style.space(5) : 0

      Image {
        id: accountLogo
        visible: accountViewButton.logoSource.toString() !== ""
        width: Style.font.bodySmall
        height: width
        anchors.verticalCenter: parent.verticalCenter
        source: accountViewButton.logoSource
        sourceSize.width: width * 2
        sourceSize.height: height * 2
        fillMode: Image.PreserveAspectFit
      }

      Text {
        text: accountViewButton.label
        color: accountViewButton.statusLevel > 0
          ? accountViewButton.foreground
          : accountViewButton.selected
          ? Style.selectedStateColor(accountViewButton.foreground, accountViewButton.accent)
          : accountViewButton.foreground
        font.family: accountViewButton.fontFamily
        font.pixelSize: accountViewButton.fontSize
        font.bold: accountViewButton.selected
        anchors.verticalCenter: parent.verticalCenter
      }

    }
  }

  component OverviewStat: BorderSurface {
    id: overviewStat
    property string label: ""
    property string value: ""
    property string help: ""

    implicitHeight: overviewStatColumn.implicitHeight + Style.space(20)
    color: root.alpha(root.foreground, 0.05)
    borderSpec: Border.flat(root.alpha(root.foreground, 0.12), 1)
    radius: Style.cornerRadius

    Column {
      id: overviewStatColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(4)

      Text {
        width: parent.width
        text: overviewStat.label
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Text {
        width: parent.width
        text: overviewStat.value
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: overviewStatHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: overviewStatHover.containsMouse && overviewStat.help !== ""
      text: overviewStat.help
      fontFamily: root.fontFamily
    }
  }

  component CompanyRow: Column {
    id: companyRow
    property var row: null
    property bool expanded: false

    spacing: Style.space(4)

    Item {
      id: companyHeader
      width: parent.width
      implicitHeight: Math.max(companyName.implicitHeight, companyValue.implicitHeight) + Style.spacing.lg

      Rectangle {
        anchors.fill: parent
        radius: Style.cornerRadius
        color: root.alpha(root.foreground, 0.05)
      }

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * root.clamp(companyRow.row ? companyRow.row.percent : 0, 0, 1)
        radius: Style.cornerRadius
        color: root.alpha(root.foreground, 0.14)
      }

      Text {
        id: companyChevron
        text: companyRow.expanded ? "▾" : "▸"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.left: parent.left
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: companyName
        text: companyRow.row ? companyRow.row.companyName : ""
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        elide: Text.ElideRight
        anchors.left: companyChevron.right
        anchors.leftMargin: Style.space(8)
        anchors.right: companyValue.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: companyValue
        text: companyRow.row
          ? usage.formatTokenCount(companyRow.row.total) + " · " + root.formatPercent(companyRow.row.percent)
          : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        anchors.right: parent.right
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: companyRow.expanded = !companyRow.expanded
      }
    }

    Column {
      visible: companyRow.expanded
      width: parent.width
      spacing: Style.space(2)

      Repeater {
        model: companyRow.row ? companyRow.row.accounts : []

        AccountRow {
          required property var modelData
          width: parent.width
          row: modelData
        }
      }
    }
  }

  component AccountRow: Item {
    id: accountRow
    property var row: null

    implicitHeight: Math.max(accountName.implicitHeight, accountValue.implicitHeight) + Style.spacing.md

    Text {
      id: accountName
      text: accountRow.row ? accountRow.row.accountName : ""
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
      anchors.left: parent.left
      anchors.leftMargin: Style.space(28)
      anchors.right: accountValue.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: accountValue
      text: accountRow.row
        ? usage.formatTokenCount(accountRow.row.total) + " · " + root.formatPercent(accountRow.row.percent)
        : ""
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    MouseArea {
      id: accountMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: accountRow.row && accountRow.row.providerIds.length > 0
        ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (accountRow.row && accountRow.row.providerIds.length > 0)
        root.selectViewId(accountRow.row.providerIds[0])
    }

    PanelToolTip {
      visible: accountMouse.containsMouse && !!accountRow.row
      text: accountRow.row
        ? root.formatPercent(accountRow.row.companyPercent) + " of company usage"
        : ""
      fontFamily: root.fontFamily
    }
  }

  // A limit window: label and percentage, meter, and reset countdown.
  component LimitRow: Column {
    id: limitRow
    property var window: null

    readonly property int statusLevel: window
      ? UsageModel.accountStatus(window.percent, -1)
      : 0

    spacing: Style.space(6)

    Item {
      width: parent.width
      implicitHeight: Math.max(limitLabel.implicitHeight, limitValue.implicitHeight)

      Text {
        id: limitLabel
        // A model-scoped window is titled after its model, and those names run
        // long enough to reach the percentage, so the title gives way first.
        text: limitRow.window ? limitRow.window.title : ""
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        anchors.left: parent.left
        anchors.right: limitValue.left
        anchors.rightMargin: Style.spacing.sm
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: limitValue
        text: limitRow.window && limitRow.window.percent >= 0
          ? Math.round(limitRow.window.percent * 100) + "%"
          : "—"
        color: root.statusColor(limitRow.statusLevel)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Meter {
      width: parent.width
      value: limitRow.window ? limitRow.window.percent : -1
      statusLevel: limitRow.statusLevel
    }

    Text {
      id: resetText
      width: parent.width
      text: {
        var remainingMs = root.resetMsFor(limitRow.window)
        return remainingMs > 0 ? "Resets in " + root.formatDuration(remainingMs) : ""
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  // Rounded track showing the percentage of the allowance used.
  component Meter: Item {
    id: meter
    property real value: -1
    property int statusLevel: 0
    property real thickness: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))

    implicitHeight: thickness

    Rectangle {
      id: meterTrack
      anchors.fill: parent
      radius: height / 2
      color: root.track
    }

    Rectangle {
      anchors.left: meterTrack.left
      anchors.verticalCenter: meterTrack.verticalCenter
      height: meterTrack.height
      radius: meterTrack.radius
      width: meterTrack.width * root.clamp(meter.value, 0, 1)
      color: root.statusColor(meter.statusLevel)

      Behavior on width {
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
      }
    }

  }

  // One row per chart period: label, bar, tokens. The current day or month is
  // picked out in full foreground so the chart reads as a run-up to now.
  component DayRow: Item {
    id: dayRow
    property var day: null
    property real ratio: 0
    property bool today: false

    implicitHeight: Math.max(dayLabel.implicitHeight, dayValue.implicitHeight) + Style.spacing.sm

    Text {
      id: dayLabel
      text: dayRow.day && String(dayRow.day.label || "") !== ""
        ? String(dayRow.day.label)
        : root.dayLabel(dayRow.day ? dayRow.day.date : "", dayRow.today)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: dayRow.today
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(52)
    }

    Rectangle {
      id: dayTrack
      anchors.left: dayLabel.right
      anchors.right: dayValue.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
      radius: height / 2
      color: root.track

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: parent.width * root.clamp(dayRow.ratio, 0, 1)
        color: dayRow.today ? root.foreground : root.alpha(root.foreground, 0.55)

        Behavior on width {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      id: dayValue
      text: usage.formatTokenCount(dayRow.day ? Number(dayRow.day.messageCount || 0) : 0)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      horizontalAlignment: Text.AlignRight
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(52)
    }

    MouseArea {
      id: dayHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: dayHover.containsMouse
      text: root.dayTooltip(dayRow.day, dayRow.today)
      fontFamily: root.fontFamily
    }
  }

  // Model rows read as a table: the share bar fills the row behind the label
  // instead of stacking under it, which keeps the whole dashboard on one screen.
  component ModelRow: Item {
    id: modelRow
    property var row: null
    property real share: 0

    implicitHeight: modelName.implicitHeight + Style.spacing.lg

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.05)
    }

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * root.clamp(modelRow.share, 0, 1)
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.14)

      Behavior on width {
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
      }
    }

    Text {
      id: modelName
      text: {
        if (!modelRow.row) return ""
        var label = modelRow.row.rank ? modelRow.row.rank + ". " : ""
        label += modelRow.row.name
        if (modelRow.row.companyName) label += " · " + modelRow.row.companyName
        return label
      }
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.right: modelTokens.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: modelTokens
      text: {
        if (!modelRow.row) return ""
        var label = usage.formatTokenCount(modelRow.row.total)
        if (modelRow.row.percent !== undefined) label += " · " + root.formatPercent(modelRow.row.percent)
        return label
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    MouseArea {
      id: modelHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: modelHover.containsMouse
      text: root.modelTooltip(modelRow.row)
      fontFamily: root.fontFamily
    }
  }
}
