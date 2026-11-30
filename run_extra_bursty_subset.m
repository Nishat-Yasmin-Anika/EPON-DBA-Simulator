%RUN_EXTRA_BURSTY_SUBSET Robustness test: Poisson vs bursty ON/OFF stress test.
%
% This is a subset, not a full replacement for the main study.
% Output:
%   extra_results/bursty_subset/bursty_subset_seed_level.csv
%   extra_results/bursty_subset/bursty_subset_summary.csv

clear; clc;
P = params_epon('full');

useFullCycles = false;
if useFullCycles
    opts.num_cycles = P.num_cycles;
    opts.warmup_cycles = P.warmup_cycles;
else
    opts.num_cycles = 5000;
    opts.warmup_cycles = 500;
end

% ON/OFF traffic parameters. Long enough bursts to stress queues, but simple
% enough to defend as a controlled robustness test.
opts.on_probability = 0.30;
opts.p_on_to_off = 0.10;
opts.p_off_to_on = opts.on_probability * opts.p_on_to_off / (1 - opts.on_probability);

traffic_models = {'poisson','onoff'};
loads = [0.4 0.5 0.7 0.9];
algorithms = {'limited','demand_proportional','excess'};
seeds = P.seeds;
A = 4;
load_weight = extra_build_load_weight(P.N, A);

outDir = fullfile('extra_results','bursty_subset');
if ~exist(outDir,'dir'), mkdir(outDir); end

nTotal = numel(traffic_models)*numel(loads)*numel(algorithms)*numel(seeds);
runCount = 0; rows = []; tStart = tic;

fprintf('Extra robustness: bursty ON/OFF subset\n');
fprintf('Runs = %d, cycles/run = %d, warmup = %d\n', nTotal, opts.num_cycles, opts.warmup_cycles);

for tmIdx = 1:numel(traffic_models)
    traffic_model = traffic_models{tmIdx};
    for algIdx = 1:numel(algorithms)
        alg = algorithms{algIdx};
        for rIdx = 1:numel(loads)
            rho = loads(rIdx);
            for sIdx = 1:numel(seeds)
                seed = seeds(sIdx);
                runCount = runCount + 1;
                fprintf('[%d/%d] traffic=%s alg=%s rho=%.2f seed=%d\n', runCount, nTotal, traffic_model, alg, rho, seed);
                res = extra_run_epon_simulator_custom(P, alg, rho, load_weight, seed, traffic_model, opts);
                rows = [rows; make_row(traffic_model, alg, rho, seed, res)]; %#ok<AGROW>
                if mod(runCount, 20) == 0
                    elapsed = toc(tStart); eta = elapsed/runCount*(nTotal-runCount);
                    fprintf('Elapsed %.1f min | ETA %.1f min\n', elapsed/60, eta/60);
                end
            end
        end
    end
end

T = struct2table(rows);
writetable(T, fullfile(outDir,'bursty_subset_seed_level.csv'));
metricVars = {'avgDelay_ms','p95Delay_ms','p99Delay_ms','throughput_Mbps','actualUtil', ...
              'fairness','avgQueue','growthRatio','saturated','wastedPctData'};
S = extra_summarize_seed_table(T, {'trafficModel','algorithm','rho'}, metricVars);
writetable(S, fullfile(outDir,'bursty_subset_summary.csv'));

fprintf('Bursty subset complete in %.1f min. Results: %s\n', toc(tStart)/60, outDir);

function row = make_row(traffic_model, alg, rho, seed, res)
    row.trafficModel = string(traffic_model);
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
