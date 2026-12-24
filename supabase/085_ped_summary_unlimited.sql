-- 085 · פגישות עם מחנכים (ימ"מ/ממ"י): "תמצית ומסקנות" בלי הגבלת אורך בטופס (24.12.2026, בקשת אריאל)
-- בשרת נשארת תקרת ביטחון גבוהה של 20,000 תווים (במקום 400). הורץ.
alter table public.ped_meetings drop constraint ped_meetings_summary_check;
alter table public.ped_meetings add constraint ped_meetings_summary_check check (length(summary) >= 1 and length(summary) <= 20000);
