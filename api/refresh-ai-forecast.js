const MAX_DELAY_DAYS = 730;

function isValidDelay(value) {
  return value === null || (
    Number.isInteger(value) &&
    value >= 0 &&
    value <= MAX_DELAY_DAYS
  );
}

function fail(res, status, message) {
  return res.status(status).json({ error: message });
}

module.exports = async function refreshAiForecast(req, res) {
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    return fail(res, 405, "Method not allowed.");
  }

  const {
    ANTHROPIC_API_KEY,
    ANTHROPIC_MODEL,
    CRON_SECRET,
    SUPABASE_ANON_KEY,
    SUPABASE_SERVICE_ROLE_KEY,
    SUPABASE_URL
  } = process.env;
  if (
    !ANTHROPIC_API_KEY ||
    !ANTHROPIC_MODEL ||
    !CRON_SECRET ||
    !SUPABASE_ANON_KEY ||
    !SUPABASE_SERVICE_ROLE_KEY ||
    !SUPABASE_URL
  ) {
    return fail(res, 503, "AI forecast environment is not configured.");
  }
  if (req.headers.authorization !== `Bearer ${CRON_SECRET}`) {
    return fail(res, 401, "Unauthorized.");
  }

  try {
    const headers = {
      apikey: SUPABASE_ANON_KEY,
      Authorization: `Bearer ${SUPABASE_ANON_KEY}`,
      "Content-Type": "application/json"
    };
    const [forecastResponse, trendResponse] = await Promise.all([
      fetch(`${SUPABASE_URL}/rest/v1/rpc/bashig_forecast_inputs`, {
        method: "POST",
        headers,
        body: "{}"
      }),
      fetch(`${SUPABASE_URL}/rest/v1/rpc/bashig_pr_cutoff_trend`, {
        method: "POST",
        headers,
        body: "{}"
      })
    ]);
    if (!forecastResponse.ok || !trendResponse.ok) {
      throw new Error("Could not read forecast aggregates from Supabase.");
    }

    const [forecastRows, trendRows] = await Promise.all([
      forecastResponse.json(),
      trendResponse.json()
    ]);
    const aggregateData = {
      categories: forecastRows.map(row => {
        const trend = trendRows.find(item => item.category === row.category);
        return {
          category: row.category,
          reports: {
            pr_count: row.pr_samples,
            pr_contributor_median_days: row.pr_contributor_median_days,
            pr_historical_median_days: row.pr_historical_median_days,
            correction_count: row.correction_samples,
            correction_contributor_median_days: row.correction_contributor_median_days,
            vfs_booking_count: row.vfs_book_samples,
            vfs_booking_contributor_median_days: row.vfs_book_contributor_median_days,
            vfs_booking_historical_median_days: row.vfs_book_historical_median_days,
            appointment_count: row.appointment_samples,
            appointment_contributor_median_days: row.appointment_contributor_median_days,
            appointment_historical_median_days: row.appointment_historical_median_days
          },
          daily_pr_snapshots: trend?.pr_daily_series ?? [],
          daily_vfs_snapshots: trend?.slot_daily_series ?? []
        };
      })
    };

    const anthropicResponse = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "x-api-key": ANTHROPIC_API_KEY,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json"
      },
      body: JSON.stringify({
        model: ANTHROPIC_MODEL,
        max_tokens: 1200,
        temperature: 0,
        system: [
          "Produce conservative advisory forecasts from anonymized aggregate report counts, elapsed-day medians, historical baselines, and daily cutoff snapshots.",
          "Do not infer personal outcomes from group counts. Use the historical or contributor delay as the anchor.",
          "Use daily cutoff movement only with at least 3 snapshots spanning at least 5 working days and positive, reasonably consistent movement. Otherwise ignore daily snapshots for date projection.",
          "Return integer WORKING-DAY offsets after a user's CSP submission date. Return null if a milestone has no defensible input.",
          "For correction, require at least 5 correction reports. Never invent missing historical evidence.",
          "Respond with only one JSON object. Include exactly bachelor and masters, each containing integer-or-null pr_days, correction_days, vfs_booking_days, appointment_days. No markdown or extra keys."
        ].join(" "),
        messages: [{
          role: "user",
          content: JSON.stringify(aggregateData)
        }]
      })
    });
    if (!anthropicResponse.ok) {
      throw new Error("Claude forecast request failed.");
    }
    const anthropicResult = await anthropicResponse.json();
    const text = anthropicResult.content?.find(part => part.type === "text")?.text;
    if (!text) throw new Error("Claude returned no forecast.");

    const predictions = JSON.parse(text);
    const generatedAt = new Date().toISOString();
    const rows = ["bachelor", "masters"].map(category => {
      const prediction = predictions[category];
      if (!prediction || ![
        "pr_days",
        "correction_days",
        "vfs_booking_days",
        "appointment_days"
      ].every(key => isValidDelay(prediction[key]))) {
        throw new Error("Claude returned an invalid forecast.");
      }
      return {
        category,
        generated_at: generatedAt,
        model: ANTHROPIC_MODEL,
        pr_days: prediction.pr_days,
        correction_days: prediction.correction_days,
        vfs_booking_days: prediction.vfs_booking_days,
        appointment_days: prediction.appointment_days
      };
    });

    const saveResponse = await fetch(
      `${SUPABASE_URL}/rest/v1/bashig_ai_forecasts?on_conflict=category`,
      {
        method: "POST",
        headers: {
          apikey: SUPABASE_SERVICE_ROLE_KEY,
          Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
          "Content-Type": "application/json",
          Prefer: "resolution=merge-duplicates,return=minimal"
        },
        body: JSON.stringify(rows)
      }
    );
    if (!saveResponse.ok) {
      throw new Error("Could not save Claude's forecast to Supabase.");
    }

    return res.status(200).json({ ok: true, generated_at: generatedAt });
  } catch (error) {
    console.error("AI forecast refresh failed:", error.message);
    return fail(res, 500, "AI forecast refresh failed.");
  }
};
