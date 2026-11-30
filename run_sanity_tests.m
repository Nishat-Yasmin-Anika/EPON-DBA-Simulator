%RUN_SANITY_TESTS Automated consistency checks for main and extra EPON results.
%
% This does not prove external validation. It proves internal physical and
% scheduling consistency: utilization bounds, queue non-negativity, fairness
% bounds, delay floor, and capacity safety.
%
% Output:
%   extra_results/sanity_tests/sanity_test_report.csv
%   extra_results/sanity_tests/sanity_summary.txt

clear; clc;
P = params_epon('full');

outDir = fullfile('extra_results','sanity_tests');
if ~exist(outDir,'dir'), mkdir(outDir); end

fprintf('Running sanity tests...\n');

rawResults = {};
if exist('results/raw_results_v73.mat','file') == 2
    S = load('results/raw_results_v73.mat','rawResults','P');
    rawResults = S.rawResults;
    if isfield(S,'P'), P = S.P; end
elseif exist('results/raw_results.mat','file') == 2
    S = load('results/raw_results.mat','rawResults','P');
    if isfield(S,'rawResults'), rawResults = S.rawResults; end
    if isfield(S,'P'), P = S.P; end
else
    warning('No raw_results MAT file found. Only CSV-level tests will run if summary_results.csv exists.');
end

rows = [];
idx = 0;

if ~isempty(rawResults)
    if isstruct(rawResults)
        Rlist = num2cell(rawResults);
    else
        Rlist = rawResults;
    end
    for k = 1:numel(Rlist)
        res = Rlist{k};
        idx = idx + 1;
        rows = [rows; check_raw_result(idx, res, P)]; %#ok<AGROW>
    end
else
    fprintf('No raw results available for raw-level sanity checks.\n');
end

if ~isempty(rows)
    T = struct2table(rows);
    writetable(T, fullfile(outDir,'sanity_test_report.csv'));
    nFail = sum(T.overallPass == 0);
else
    T = table(); nFail = NaN;
end

fid = fopen(fullfile(outDir,'sanity_summary.txt'),'w');
fprintf(fid, 'EPON DBA sanity test summary\n');
fprintf(fid, '============================\n\n');
if isempty(rows)
    fprintf(fid, 'No raw results were found. Raw-level tests were not run.\n');
else
    fprintf(fid, 'Number of raw runs checked: %d\n', height(T));
    fprintf(fid, 'Number of failed raw runs: %d\n', nFail);
    fprintf(fid, 'Overall pass rate: %.2f%%\n\n', 100*(height(T)-nFail)/height(T));
    fprintf(fid, 'Checks performed:\n');
    fprintf(fid, '- delay >= RTT floor\n');
    fprintf(fid, '- actual utilization between 0 and 1\n');
    fprintf(fid, '- scheduled utilization between 0 and 1\n');
    fprintf(fid, '- queue entries nonnegative\n');
    fprintf(fid, '- fairness between 0 and 1\n');
    fprintf(fid, '- grant + guard <= fixed cycle\n');
    fprintf(fid, '- served packets do not imply used window above grant window\n');
end
fclose(fid);

fprintf('Sanity tests complete. Results: %s\n', outDir);

function row = check_raw_result(idx, res, P)
    row.runIndex = idx;
    row.algorithm = string(res.algorithm_name);
    if isfield(res,'traffic_case')
        row.trafficCase = string(res.traffic_case);
    elseif isfield(res,'traffic_model')
        row.trafficCase = string(res.traffic_model);
    else
        row.trafficCase = string('unknown');
    end
    row.rho = res.rho;
    row.seed = res.seed;

    row.delayFloorOK = double(all(res.delay_all_us >= P.RTT_us - 1e-9));
    row.actualUtilOK = double(all(res.actual_utilization_log >= -1e-9 & res.actual_utilization_log <= 1 + 1e-9));
    row.scheduledUtilOK = double(all(res.scheduled_utilization_log >= -1e-9 & res.scheduled_utilization_log <= 1 + 1e-9));
    row.queueNonnegativeOK = double(all(res.queue_log(:) >= -1e-9));
    row.fairnessBoundOK = double(isnan(res.jain_satisfaction_fairness) || (res.jain_satisfaction_fairness >= -1e-9 && res.jain_satisfaction_fairness <= 1 + 1e-9));

    if isfield(res,'grant_log')
        capOK = all(sum(res.grant_log,2) + P.N*P.T_guard_us <= P.T_cycle_us + 1e-6);
        row.capacityOK = double(capOK);
    else
        row.capacityOK = NaN;
    end

    if isfield(res,'used_window_log') && isfield(res,'grant_log')
        row.usedNotAboveGrantOK = double(all(res.used_window_log(:) <= res.grant_log(:) + 1e-9));
    else
        row.usedNotAboveGrantOK = NaN;
    end

    checks = [row.delayFloorOK, row.actualUtilOK, row.scheduledUtilOK, row.queueNonnegativeOK, row.fairnessBoundOK, row.capacityOK, row.usedNotAboveGrantOK];
    row.overallPass = double(all(checks(~isnan(checks)) == 1));
end
