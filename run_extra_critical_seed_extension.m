%RUN_EXTRA_CRITICAL_SEED_EXTENSION Add seeds 6:20 for critical asymmetric cases.
%
% Purpose:
%   Tightens confidence intervals where the thesis result is most important:
%   around the collapse threshold and at high asymmetric load.
%
% Output:
%   extra_results/critical_seed_extension/critical_seed_extension_seed_level.csv
%   extra_results/critical_seed_extension/critical_seed_extension_summary.csv

clear; clc;
P = params_epon('full');

% Match the main run length for critical confirmation.
opts.num_cycles = P.num_cycles;
opts.warmup_cycles = P.warmup_cycles;

loads = [0.4 0.5 0.7 0.9];
algorithms = {'fixed','limited','demand_proportional','excess'};
seeds = 6:20;
A = 4;
traffic_model = 'poisson';
load_weight = extra_build_load_weight(P.N, A);

outDir = fullfile('extra_results','critical_seed_extension');
if ~exist(outDir,'dir'), mkdir(outDir); end

nTotal = numel(loads)*numel(algorithms)*numel(seeds);
runCount = 0; rows = []; tStart = tic;

fprintf('Extra robustness: critical seed extension\n');
fprintf('Runs = %d, cycles/run = %d, warmup = %d\n', nTotal, opts.num_cycles, opts.warmup_cycles);

for algIdx = 1:numel(algorithms)
    alg = algorithms{algIdx};
    for rIdx = 1:numel(loads)
        rho = loads(rIdx);
        for sIdx = 1:numel(seeds)
            seed = seeds(sIdx);
            runCount = runCount + 1;
            fprintf('[%d/%d] alg=%s rho=%.2f seed=%d\n', runCount, nTotal, alg, rho, seed);
            res = extra_run_epon_simulator_custom(P, alg, rho, load_weight, seed, traffic_model, opts);
            rows = [rows; make_row(alg, rho, seed, res)]; %#ok<AGROW>
            if mod(runCount, 20) == 0
                elapsed = toc(tStart); eta = elapsed/runCount*(nTotal-runCount);
                fprintf('Elapsed %.1f min | ETA %.1f min\n', elapsed/60, eta/60);
            end
        end
    end
end

T = struct2table(rows);
writetable(T, fullfile(outDir,'critical_seed_extension_seed_level.csv'));
metricVars = {'avgDelay_ms','p95Delay_ms','p99Delay_ms','throughput_Mbps','actualUtil', ...
              'fairness','avgQueue','growthRatio','saturated','wastedPctData'};
S = extra_summarize_seed_table(T, {'algorithm','rho'}, metricVars);
writetable(S, fullfile(outDir,'critical_seed_extension_summary.csv'));

fprintf('Critical seed extension complete in %.1f min. Results: %s\n', toc(tStart)/60, outDir);

function row = make_row(alg, rho, seed, res)
    row.algorithm = string(alg);
    row.rho = rho;
    row.seed = seed;
    row.avgDelay_ms = res.avg_delay_us/1000;
    row.p95Delay_ms = res.p95_delay_us/1000;
    row.p99Delay_ms = res.p99_delay_us/1000;
    row.throughput_Mbps = res.avg_throughput_Mbps;
    row.actualUtil = res.avg_actual_utilization;
    row.scheduledUtil = res.avg_scheduled_utilization;
    row.fairness = res.jain_satisfaction_fairness;
    row.avgQueue = res.avg_queue_length_total;
    row.growthRatio = res.queue_growth_ratio;
    row.saturated = double(res.is_saturated);
    row.wasted_us = res.avg_wasted_window_us;
    row.wastedPctData = res.wasted_pct_data;
end
