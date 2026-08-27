// Pure identity and aggregation logic for the agents panel. Keep this file
// Qt-free so its record rules can be checked without starting the shell.

const TOKEN_FIELDS = [
  "inputTokens",
  "outputTokens",
  "cacheReadInputTokens",
  "cacheCreationInputTokens"
]
const WEEK_DAYS = 7
const MONTH_DAYS = 30
const YEAR_DAYS = 366

function weekDays() { return WEEK_DAYS }
function monthDays() { return MONTH_DAYS }
function yearDays() { return YEAR_DAYS }

function numberValue(value) {
  var number = Number(value || 0)
  return isFinite(number) ? Math.round(number) : 0
}

// Account limit states use the fullest reported window. Prepaid balances use
// the inverse ratio because they drain toward zero.
function accountStatus(limitPercent, balanceRemainingRatio) {
  var used = Number(limitPercent)
  var remaining = Number(balanceRemainingRatio)
  if ((isFinite(used) && used >= 0.95) || (isFinite(remaining) && remaining >= 0 && remaining <= 0.05))
    return 2
  if ((isFinite(used) && used >= 0.75) || (isFinite(remaining) && remaining >= 0 && remaining <= 0.25))
    return 1
  return 0
}

function defaultCompany(providerId, providerName) {
  var id = String(providerId || "").toLowerCase()
  if (/^claude(?:-|$)/.test(id)) return { id: "anthropic", name: "Anthropic" }
  if (/^codex(?:-|$)/.test(id)) return { id: "openai", name: "OpenAI" }
  if (/^fireworks(?:-|$)/.test(id)) return { id: "fireworks", name: "Fireworks" }
  return { id: id || "unknown", name: String(providerName || providerId || "Unknown") }
}

// Explicit record metadata wins. The fallbacks keep current collector records
// and older synced snapshots compatible with the aggregate view.
function identity(record, synced) {
  var primary = record || {}
  var fallback = synced || {}
  var providerId = String(primary.id || primary.providerId || fallback.id || fallback.providerId || "")
  var providerName = String(primary.name || primary.providerName || fallback.name || fallback.providerName || providerId)
  var inferred = defaultCompany(providerId, providerName)
  var companyId = String(primary.companyId || fallback.companyId || inferred.id)
  var companyName = String(primary.companyName || fallback.companyName || inferred.name)
  return {
    providerId: providerId,
    providerName: providerName,
    companyId: companyId,
    companyName: companyName,
    accountId: String(primary.accountId || fallback.accountId || providerId),
    accountName: String(primary.accountName || fallback.accountName || providerName)
  }
}

function emptyTokenBucket() {
  return {
    inputTokens: 0,
    outputTokens: 0,
    cacheReadInputTokens: 0,
    cacheCreationInputTokens: 0
  }
}

function combineNumber(additive, current, value) {
  return additive
    ? numberValue(current) + numberValue(value)
    : Math.max(numberValue(current), numberValue(value))
}

function combineBucket(additive, target, source) {
  var value = source || {}
  for (var i = 0; i < TOKEN_FIELDS.length; i++) {
    var field = TOKEN_FIELDS[i]
    target[field] = combineNumber(additive, target[field], value[field])
  }
}

function bucketTotal(bucket) {
  var value = bucket || {}
  var total = 0
  for (var i = 0; i < TOKEN_FIELDS.length; i++) total += numberValue(value[TOKEN_FIELDS[i]])
  return total
}

function canonicalModelId(raw) {
  var value = String(raw || "unknown")
  return value.replace(/-\d{8}$/, "") || "unknown"
}

function modelWordCase(word) {
  if (word === "gpt") return "GPT"
  if (word === "deepseek") return "DeepSeek"
  return word.charAt(0).toUpperCase() + word.slice(1)
}

function friendlyModelName(id) {
  if (!id) return "Unknown"
  var name = canonicalModelId(id).replace(/^claude-/, "")
  var parts = name.split("-")
  var words = []
  var version = []
  for (var i = 0; i < parts.length; i++) {
    var part = parts[i]
    if (part === "") continue
    if (/^\d/.test(part)) {
      version.push(part)
      continue
    }
    if (version.length > 0) {
      words.push(version.join("."))
      version = []
    }
    words.push(modelWordCase(part))
  }
  if (version.length > 0) words.push(version.join("."))
  return words.length > 0 ? words.join(" ") : "Unknown"
}

function addOnce(values, value) {
  if (values.indexOf(value) === -1) values.push(value)
}

function recentTotal(recentDays, dayCount) {
  var days = Array.isArray(recentDays) ? recentDays : []
  var count = Math.min(days.length, Math.max(0, numberValue(dayCount)))
  var total = 0
  for (var i = days.length - count; i < days.length; i++)
    total += numberValue(days[i].messageCount)
  return total
}

function dailyAverage(recentDays, dayCount) {
  var days = Array.isArray(recentDays) ? recentDays : []
  var count = Math.min(days.length, Math.max(0, numberValue(dayCount)))
  return count > 0 ? Math.round(recentTotal(days, count) / count) : 0
}

function firstRecentDate(provider) {
  var explicit = String(provider.historyStartDate || "")
  if (explicit !== "") return explicit

  var days = Array.isArray(provider.recentDays) ? provider.recentDays : []
  var first = ""
  for (var i = 0; i < days.length; i++) {
    var date = String((days[i] || {}).date || "")
    if (date !== "" && (first === "" || date < first)) first = date
  }
  return first
}

function aggregate(providers, recentDates) {
  var dates = Array.isArray(recentDates) ? recentDates : []
  var companyMap = {}
  var list = Array.isArray(providers) ? providers : []
  var historyStartDate = ""

  function companyAcc(provider) {
    var key = String(provider.companyId || "unknown")
    if (companyMap[key]) return companyMap[key]
    var recent = {}
    for (var i = 0; i < dates.length; i++) recent[dates[i]] = 0
    companyMap[key] = {
      companyId: key,
      companyName: String(provider.companyName || key),
      accounts: {},
      recentByDay: recent,
      modelUsage: {},
      todayTokens: 0,
      total: 0
    }
    return companyMap[key]
  }

  function accountAcc(company, provider) {
    var key = String(provider.accountId || provider.providerId || "unknown")
    if (company.accounts[key]) return company.accounts[key]
    var recent = {}
    for (var i = 0; i < dates.length; i++) recent[dates[i]] = 0
    company.accounts[key] = {
      accountId: key,
      accountName: String(provider.accountName || provider.providerName || key),
      providerIds: [],
      recentByDay: recent,
      modelUsage: {},
      todayTokens: 0
    }
    return company.accounts[key]
  }

  for (var providerIndex = 0; providerIndex < list.length; providerIndex++) {
    var provider = list[providerIndex] || {}
    var providerStartDate = firstRecentDate(provider)
    if (providerStartDate !== "" && (historyStartDate === "" || providerStartDate < historyStartDate))
      historyStartDate = providerStartDate
    var company = companyAcc(provider)
    var account = accountAcc(company, provider)
    var additive = String(provider.usageScope || "device") !== "account"
    addOnce(account.providerIds, String(provider.providerId || ""))
    account.todayTokens = combineNumber(additive, account.todayTokens, provider.todayTotalTokens)

    var recentDays = Array.isArray(provider.recentDays) ? provider.recentDays : []
    for (var dayIndex = 0; dayIndex < recentDays.length; dayIndex++) {
      var day = recentDays[dayIndex] || {}
      var date = String(day.date || "")
      if (account.recentByDay[date] !== undefined)
        account.recentByDay[date] = combineNumber(additive, account.recentByDay[date], day.messageCount)
    }

    var usage = provider.modelUsage || {}
    for (var rawModelId in usage) {
      var modelId = canonicalModelId(rawModelId)
      var bucket = account.modelUsage[modelId]
      if (!bucket) bucket = account.modelUsage[modelId] = emptyTokenBucket()
      combineBucket(additive, bucket, usage[rawModelId])
    }
  }

  var companies = []
  var models = []
  var globalRecent = {}
  var globalTotal = 0
  var globalToday = 0
  var accountCount = 0
  for (var dateIndex = 0; dateIndex < dates.length; dateIndex++) globalRecent[dates[dateIndex]] = 0

  for (var companyId in companyMap) {
    var company = companyMap[companyId]
    var accounts = []

    for (var accountId in company.accounts) {
      var account = company.accounts[accountId]
      var accountTotal = 0
      var accountModels = []
      for (var modelId in account.modelUsage) {
        var accountBucket = account.modelUsage[modelId]
        var total = bucketTotal(accountBucket)
        accountTotal += total
        accountModels.push({ modelId: modelId, total: total })

        var companyBucket = company.modelUsage[modelId]
        if (!companyBucket) companyBucket = company.modelUsage[modelId] = emptyTokenBucket()
        combineBucket(true, companyBucket, accountBucket)
      }
      accountModels.sort(function(a, b) { return b.total - a.total })

      company.total += accountTotal
      company.todayTokens += account.todayTokens
      for (var accountDateIndex = 0; accountDateIndex < dates.length; accountDateIndex++) {
        var accountDate = dates[accountDateIndex]
        company.recentByDay[accountDate] += numberValue(account.recentByDay[accountDate])
      }
      accounts.push({
        accountId: account.accountId,
        accountName: account.accountName,
        providerIds: account.providerIds,
        todayTokens: account.todayTokens,
        total: accountTotal,
        modelCount: accountModels.length
      })
    }

    accounts.sort(function(a, b) { return b.total - a.total })
    accountCount += accounts.length
    globalTotal += company.total
    globalToday += company.todayTokens
    for (var companyDateIndex = 0; companyDateIndex < dates.length; companyDateIndex++) {
      var companyDate = dates[companyDateIndex]
      globalRecent[companyDate] += numberValue(company.recentByDay[companyDate])
    }

    for (var companyModelId in company.modelUsage) {
      var bucket = company.modelUsage[companyModelId]
      models.push({
        companyId: company.companyId,
        companyName: company.companyName,
        modelId: companyModelId,
        name: friendlyModelName(companyModelId),
        total: bucketTotal(bucket),
        input: numberValue(bucket.inputTokens),
        output: numberValue(bucket.outputTokens),
        cacheRead: numberValue(bucket.cacheReadInputTokens),
        cacheWrite: numberValue(bucket.cacheCreationInputTokens)
      })
    }

    companies.push({
      companyId: company.companyId,
      companyName: company.companyName,
      todayTokens: company.todayTokens,
      total: company.total,
      accounts: accounts
    })
  }

  companies.sort(function(a, b) { return b.total - a.total })
  models.sort(function(a, b) { return b.total - a.total })
  for (var companyIndex = 0; companyIndex < companies.length; companyIndex++) {
    var companyRow = companies[companyIndex]
    companyRow.percent = globalTotal > 0 ? companyRow.total / globalTotal : 0
    for (var accountIndex = 0; accountIndex < companyRow.accounts.length; accountIndex++) {
      var accountRow = companyRow.accounts[accountIndex]
      accountRow.percent = globalTotal > 0 ? accountRow.total / globalTotal : 0
      accountRow.companyPercent = companyRow.total > 0 ? accountRow.total / companyRow.total : 0
    }
  }
  for (var modelIndex = 0; modelIndex < models.length; modelIndex++) {
    models[modelIndex].rank = modelIndex + 1
    models[modelIndex].percent = globalTotal > 0 ? models[modelIndex].total / globalTotal : 0
  }

  var recentDays = []
  for (var recentIndex = 0; recentIndex < dates.length; recentIndex++) {
    var recentDate = dates[recentIndex]
    if (historyStartDate === "" || recentDate >= historyStartDate)
      recentDays.push({ date: recentDate, messageCount: globalRecent[recentDate] || 0 })
  }

  return {
    todayTokens: globalToday,
    totalTokens: globalTotal,
    weeklyDailyAverageTokens: dailyAverage(recentDays, WEEK_DAYS),
    monthlyDailyAverageTokens: dailyAverage(recentDays, MONTH_DAYS),
    monthTokens: recentTotal(recentDays, MONTH_DAYS),
    historyDays: recentDays.length,
    companyCount: companies.length,
    accountCount: accountCount,
    recentDays: recentDays,
    companies: companies,
    models: models
  }
}
