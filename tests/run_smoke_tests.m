function run_smoke_tests
%RUN_SMOKE_TESTS Small invariant checks; run from repository root.
    P = params_epon('quick');
    P.num_cycles = 80; P.warmup_cycles = 10;
    for t = 1:numel(P.traffic_cases)
        traffic = P.traffic_cases{t};
        reference = [];
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            r = run_epon_simulator(P,alg,0.7,traffic,1);
            if isempty(reference), reference = r.demand_log; end
            assert(isequal(reference,r.demand_log),'Traffic mismatch across methods.');
            assert(all(r.queue_log(:)>=0) && all(r.served_log(:)>=0));
            assert(all(sum(r.grant_log,2)<=P.T_data_us+1e-8));
            assert(all(r.actual_utilization_log<=r.scheduled_utilization_log+1e-8));
            assert(all(r.scheduled_utilization_log<=1+1e-8));
            assert(all(r.wasted_window_log>=-1e-8));
            assert(isequal(diff(r.queue_log,1,1),r.demand_log(2:end,:)-r.served_log(2:end,:)));
            assert(all(r.delay_all_us>=P.T_cycle_us+P.RTT_us-1e-8));
            assert(isnan(r.jain_satisfaction_fairness) || (r.jain_satisfaction_fairness>=0 && r.jain_satisfaction_fairness<=1+1e-8));
            r2 = run_epon_simulator(P,alg,0.7,traffic,2);
            s = average_seed_results({r,r2});
            assert(s.n_seeds==2 && abs(s.avg_actual_utilization-mean([r.avg_actual_utilization,r2.avg_actual_utilization]))<1e-12);
            assert(s.is_saturated==(s.queue_growth_ratio>2));
        end
    end
    fprintf('EPON smoke tests passed.\n');
end
