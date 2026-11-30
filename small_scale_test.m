%SMALL_SCALE_TEST Fast sanity run before full thesis simulation.
%
% Run this first. It uses N=4, two load values, two seeds, and only 300
% cycles. It checks whether the simulator executes and basic values stay
% within valid ranges.

clear; clc;

P = params_epon('quick');

if ~exist(P.output_dir, 'dir')
    mkdir(P.output_dir);
end
if ~exist(P.figure_dir, 'dir')
    mkdir(P.figure_dir);
end

fprintf('Small-scale EPON DBA sanity test\n');
fprintf('N = %d, cycles = %d, warmup = %d\n', P.N, P.num_cycles, P.warmup_cycles);
fprintf('T_data = %.3f us, W_max = %.3f us\n\n', P.T_data_us, P.W_max_us);

summaries = {};
summaryIdx = 0;

tic;
for tcIdx = 1:numel(P.traffic_cases)
    traffic_case = P.traffic_cases{tcIdx};

    for algIdx = 1:numel(P.algorithms)
        alg = P.algorithms{algIdx};

        for rIdx = 1:numel(P.load_values)
            rho = P.load_values(rIdx);
            seedResults = cell(1, numel(P.seeds));

            for sIdx = 1:numel(P.seeds)
                seed = P.seeds(sIdx);
                fprintf('Quick run: traffic=%s, alg=%s, rho=%.1f, seed=%d\n', ...
                    traffic_case, alg, rho, seed);
                seedResults{sIdx} = run_epon_simulator(P, alg, rho, traffic_case, seed);
            end

            summaryIdx = summaryIdx + 1;
            summaries{summaryIdx} = average_seed_results(seedResults);
        end
    end
end
elapsed = toc;

T = make_result_tables(summaries, P);
plot_results(T, summaries, P);

% Basic sanity checks
assert(all(T.actualUtil <= 1 + 1e-9), 'Actual utilization exceeded 1.');
assert(all(T.scheduledUtil <= 1 + 1e-9), 'Scheduled utilization exceeded 1.');
validFair = ~isnan(T.fairness);
assert(all(T.fairness(validFair) <= 1 + 1e-9 & T.fairness(validFair) >= 0 - 1e-9), 'Fairness outside [0,1].');

save(fullfile(P.output_dir, 'quick_results.mat'), 'summaries', 'P', 'T');

disp(' ');
disp('Small-scale sanity test complete. Summary:');
disp(T(:, {'traffic','alg','rho','avgDelay_ms','actualUtil','fairness','saturated'}));
fprintf('\nElapsed time: %.2f seconds\n', elapsed);
fprintf('Quick CSV saved to: %s\n', fullfile(P.output_dir, 'summary_results.csv'));
fprintf('Quick figures saved to: %s\n', P.figure_dir);
