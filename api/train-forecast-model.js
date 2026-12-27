const MINIMUM_TRAINING_SAMPLES = 20;
const MINIMUM_TRAINING_ROWS = 12;
const HALF_LIFE_DAYS = 120;
const MILESTONES = {
  pr: "pr_delay_days",
  correction: "correction_delay_days",
  vfs_booking: "vfs_booking_delay_days",
  appointment: "appointment_delay_days"
};

function fail(res, status, message) {
  return res.status(status).json({ error: message });
}

function calendarDaysBetween(start, end) {
  return Math.round((Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / 86400000);
}

function countWorkingDays(start, end) {
  const date = new Date(`${start}T00:00:00Z`);
  const last = new Date(`${end}T00:00:00Z`);
  let count = 0;
  while (date < last) {
    date.setUTCDate(date.getUTCDate() + 1);
    if (![0, 5, 6].includes(date.getUTCDay())) count += 1;
  }
  return count;
}

function trainingRows(examples, category, field) {
  return examples
    .filter(row =>
      row.category === category &&
      Number.isFinite(row[field]) &&
      row[field] >= 0 &&
      row[field] <= 730 &&
      typeof row.csp_submission_date === "string"
    )
    .map(row => ({
      submissionDate: row.csp_submission_date,
      delay: row[field]
    }))
    .sort((left, right) => left.submissionDate.localeCompare(right.submissionDate));
}

function weightFor(date, referenceDate) {
  const ageDays = Math.max(0, calendarDaysBetween(date, referenceDate));
  return 2 ** (-ageDays / HALF_LIFE_DAYS);
}

function weightedMedian(rows, referenceDate) {
  const sorted = rows
    .map(row => ({ ...row, weight: weightFor(row.submissionDate, referenceDate) }))
    .sort((left, right) => left.delay - right.delay);
  const totalWeight = sorted.reduce((sum, row) => sum + row.weight, 0);
  let accumulated = 0;
  for (const row of sorted) {
    accumulated += row.weight;
    if (accumulated >= totalWeight / 2) return row.delay;
  }
  return sorted.at(-1)?.delay ?? null;
}

function fitWeightedRegression(rows) {
  const referenceDate = rows.at(-1).submissionDate;
  const points = rows.map(row => ({
    x: calendarDaysBetween(referenceDate, row.submissionDate) / 365,
    y: row.delay,
    weight: weightFor(row.submissionDate, referenceDate)
  }));
  const totalWeight = points.reduce((sum, point) => sum + point.weight, 0);
  const meanX = points.reduce((sum, point) => sum + point.x * point.weight, 0) / totalWeight;
  const meanY = points.reduce((sum, point) => sum + point.y * point.weight, 0) / totalWeight;
  const covariance = points.reduce(
    (sum, point) => sum + point.weight * (point.x - meanX) * (point.y - meanY),
    0
  );
  const variance = points.reduce(
    (sum, point) => sum + point.weight * (point.x - meanX) ** 2,
    0
  );
  const slope = variance < 0.0001 ? 0 : Math.max(-60, Math.min(60, covariance / variance));
  const intercept = meanY - slope * meanX;
  return { referenceDate, intercept, slope };
}

function predict(model, submissionDate) {
  const yearsFromReference = calendarDaysBetween(model.referenceDate, submissionDate) / 365;
  return Math.max(0, Math.min(730, model.intercept + model.slope * yearsFromReference));
}

function meanAbsoluteError(rows, predictor) {
  if (!rows.length) return null;
  return rows.reduce((sum, row) => sum + Math.abs(row.delay - predictor(row)), 0) / rows.length;
}

function trainQueuePace(series, category, milestone, cutoffKey, lowCutoffKey = null) {
  const snapshots = series
    .filter(row =>
      typeof row.report_date === "string" &&
      typeof row[cutoffKey] === "string" &&
      Number.isFinite(Date.parse(`${row.report_date}T00:00:00Z`)) &&
      Number.isFinite(Date.parse(`${row[cutoffKey]}T00:00:00Z`))
    )
    .map(row => {
      const highCutoff = Date.parse(`${row[cutoffKey]}T00:00:00Z`);
      const lowCutoff = lowCutoffKey && typeof row[lowCutoffKey] === "string"
        ? Date.parse(`${row[lowCutoffKey]}T00:00:00Z`)
        : NaN;
      return {
        ...row,
        model_cutoff_date: Number.isFinite(lowCutoff)
          ? new Date((lowCutoff + highCutoff) / 2).toISOString().slice(0, 10)
          : row[cutoffKey]
      };
    })
    .sort((left, right) => left.report_date.localeCompare(right.report_date));
  if (snapshots.length < 3) return null;

  const first = snapshots[0];
  const latest = snapshots.at(-1);
  const spanWorkdays = countWorkingDays(first.report_date, latest.report_date);
  const cutoffAdvance = calendarDaysBetween(first.model_cutoff_date, latest.model_cutoff_date);
  if (spanWorkdays < 5 || cutoffAdvance <= 0) return null;

  const points = snapshots.map(snapshot => {
    const ageWorkdays = countWorkingDays(snapshot.report_date, latest.report_date);
    return {
      x: countWorkingDays(first.report_date, snapshot.report_date),
      y: calendarDaysBetween(first.model_cutoff_date, snapshot.model_cutoff_date),
      weight: 2 ** (-ageWorkdays / 10)
    };
  });
  const totalWeight = points.reduce((sum, point) => sum + point.weight, 0);
  const meanX = points.reduce((sum, point) => sum + point.x * point.weight, 0) / totalWeight;
  const meanY = points.reduce((sum, point) => sum + point.y * point.weight, 0) / totalWeight;
  const covariance = points.reduce(
    (sum, point) => sum + point.weight * (point.x - meanX) * (point.y - meanY),
    0
  );
  const variance = points.reduce(
    (sum, point) => sum + point.weight * (point.x - meanX) ** 2,
    0
  );
  if (variance < 1) return null;
  const rate = covariance / variance;
  if (!Number.isFinite(rate) || rate < 0.1 || rate > 2) return null;

  return {
    category,
    milestone,
    report_count: snapshots.length,
    first_report_date: first.report_date,
    latest_report_date: latest.report_date,
    first_cutoff_date: first[cutoffKey],
    latest_cutoff_date: latest[cutoffKey],
    cutoff_days_per_workday: Number(rate.toFixed(4))
  };
}

function train(rows, category, milestone) {
  if (rows.length < MINIMUM_TRAINING_SAMPLES) return null;
  const submissionDates = [...new Set(rows.map(row => row.submissionDate))];
  if (submissionDates.length < 5) return null;
  const splitDate = submissionDates[Math.floor(submissionDates.length * 0.8)];
  const training = rows.filter(row => row.submissionDate < splitDate);
  const holdout = rows.filter(row => row.submissionDate >= splitDate);
  if (training.length < MINIMUM_TRAINING_ROWS || holdout.length < 3) return null;

  const baselineReference = training.at(-1).submissionDate;
  const baselinePrediction = weightedMedian(training, baselineReference);
  const baselineMae = meanAbsoluteError(holdout, () => baselinePrediction);
  const holdoutModel = fitWeightedRegression(training);
  const modelMae = meanAbsoluteError(holdout, row => predict(holdoutModel, row.submissionDate));
  const finalModel = fitWeightedRegression(rows);

  return {
    category,
    milestone,
    reference_submission_date: finalModel.referenceDate,
    intercept_calendar_days: Number(finalModel.intercept.toFixed(3)),
    slope_calendar_days_per_year: Number(finalModel.slope.toFixed(3)),
    training_sample_count: rows.length,
    holdout_mae: Number(modelMae.toFixed(3)),
    baseline_mae: Number(baselineMae.toFixed(3)),
    use_model: modelMae < baselineMae
  };
}

module.exports = async function trainForecastModel(req, res) {
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    return fail(res, 405, "Method not allowed.");
  }

  const { CRON_SECRET, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_URL } = process.env;
  if (!CRON_SECRET || !SUPABASE_SERVICE_ROLE_KEY || !SUPABASE_URL) {
    return fail(res, 503, "Forecast model environment is not configured.");
  }
  if (req.headers.authorization !== `Bearer ${CRON_SECRET}`) {
    return fail(res, 401, "Unauthorized.");
  }

  try {
    const headers = {
      apikey: SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
      "Content-Type": "application/json"
    };
    const [examplesResponse, trendResponse] = await Promise.all([
      fetch(`${SUPABASE_URL}/rest/v1/rpc/bashig_training_examples`, {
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
    if (!examplesResponse.ok || !trendResponse.ok) {
      throw new Error("Could not read anonymized training examples and daily snapshots.");
    }
    const [examples, trends] = await Promise.all([
      examplesResponse.json(),
      trendResponse.json()
    ]);
    const models = [];
    for (const category of ["bachelor", "masters"]) {
      for (const [milestone, field] of Object.entries(MILESTONES)) {
        const model = train(trainingRows(examples, category, field), category, milestone);
        if (model) models.push(model);
      }
    }

    if (models.length) {
      const saveResponse = await fetch(
        `${SUPABASE_URL}/rest/v1/bashig_trained_forecasts?on_conflict=category,milestone`,
        {
          method: "POST",
          headers: {
            ...headers,
            Prefer: "resolution=merge-duplicates,return=minimal"
          },
          body: JSON.stringify(models.map(model => ({
            ...model,
            trained_at: new Date().toISOString()
          })))
        }
      );
      if (!saveResponse.ok) throw new Error("Could not save trained forecast models.");
    }

    const queueTrends = [];
    for (const trend of trends) {
      const prSnapshots = Array.isArray(trend.pr_daily_series) ? trend.pr_daily_series : [];
      const slotSnapshots = Array.isArray(trend.slot_daily_series) ? trend.slot_daily_series : [];
      const prModel = trainQueuePace(prSnapshots, trend.category, "pr", "cutoff_date");
      const slotModel = trainQueuePace(
        slotSnapshots,
        trend.category,
        "vfs_booking",
        "high_date",
        "low_date"
      );
      if (prModel) queueTrends.push(prModel);
      if (slotModel) queueTrends.push(slotModel);
    }

    if (queueTrends.length) {
      const queueSaveResponse = await fetch(
        `${SUPABASE_URL}/rest/v1/bashig_trained_queue_trends?on_conflict=category,milestone`,
        {
          method: "POST",
          headers: {
            ...headers,
            Prefer: "resolution=merge-duplicates,return=minimal"
          },
          body: JSON.stringify(queueTrends.map(model => ({
            ...model,
            trained_at: new Date().toISOString()
          })))
        }
      );
      if (!queueSaveResponse.ok) throw new Error("Could not save trained daily queue models.");
    }

    return res.status(200).json({
      ok: true,
      trained_models: models.length,
      models_in_use: models.filter(model => model.use_model).length,
      queue_trend_models: queueTrends.length
    });
  } catch (error) {
    console.error("Forecast model training failed:", error.message);
    return fail(res, 500, "Forecast model training failed.");
  }
};
