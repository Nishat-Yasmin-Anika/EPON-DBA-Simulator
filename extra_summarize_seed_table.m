function S = extra_summarize_seed_table(T, groupVars, metricVars)
%EXTRA_SUMMARIZE_SEED_TABLE Mean/std/95% CI by grouped variables.
% Uses only base MATLAB table operations.

    if isempty(T)
        S = table();
        return;
    end

    G = findgroups(T(:, groupVars));
    groupTable = unique(T(:, groupVars), 'rows', 'stable');
    nGroups = height(groupTable);
    S = groupTable;

    % Number of replications per group
    nRep = splitapply(@numel, T.(metricVars{1}), G);
    S.nSeeds = nRep;

    for m = 1:numel(metricVars)
        varName = metricVars{m};
        x = T.(varName);
        mu = splitapply(@(v) mean(v,'omitnan'), x, G);
        sd = splitapply(@(v) std(v,'omitnan'), x, G);
        n = splitapply(@(v) sum(~isnan(v)), x, G);
        ci = zeros(size(mu));
        for i = 1:numel(mu)
            if n(i) <= 1 || isnan(sd(i))
                ci(i) = NaN;
            else
                ci(i) = extra_tcrit_975(n(i)-1) * sd(i) / sqrt(n(i));
            end
        end
        S.([varName '_mean']) = mu;
        S.([varName '_std']) = sd;
        S.([varName '_ci95']) = ci;
        S.([varName '_ciLow']) = mu - ci;
        S.([varName '_ciHigh']) = mu + ci;
    end
end

function tcrit = extra_tcrit_975(df)
% Conservative t critical values for two-sided 95% CI.
% Avoids requiring Statistics Toolbox tinv().
    tableVals = [1 12.706; 2 4.303; 3 3.182; 4 2.776; 5 2.571; ...
                 6 2.447; 7 2.365; 8 2.306; 9 2.262; 10 2.228; ...
                 11 2.201; 12 2.179; 13 2.160; 14 2.145; 15 2.131; ...
                 16 2.120; 17 2.110; 18 2.101; 19 2.093; 20 2.086; ...
                 25 2.060; 30 2.042; 40 2.021; 60 2.000; 120 1.980];
    if df <= 0
        tcrit = NaN;
    elseif df >= 120
        tcrit = 1.960;
    else
        idx = find(tableVals(:,1) >= df, 1, 'first');
        tcrit = tableVals(idx,2);
    end
end
