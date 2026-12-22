function [T4, TT] = nightTables(P, groups, varargin)
%NIGHTTABLES  Per-night still and swimming fractions (Table 4, Fig. 2A,B,
%Fig. S2) and per-night trend tests across the dark phase, from the
%nightProfile results of several groups.
%
%   [T4, TT] = nightTables({P102, P105, P104, P61, P51, P52, P54}, ...
%                          {'10-A', '10-B', '10-C', '6-A', '5-A', '5-B', '5-C'}, ...
%                          'OutFolder', [DATA_ROOT 'check'])
%
%   P: cell of nightProfile outputs (one per group); groups: their labels.
%   T4 (table4_allGroups.xlsx): one row per night with the still and
%      (followedPerDarkSample = followed animals; detectedPerDarkSample =
%      followed + lost, after keeping the darkest N; candidatesPerDarkSample =
%      dark spots before that cap)
%      swimming percentages of the followed animals in the dark and in the
%      following light phase (pooled counts), the hours of each phase and
%      the animals detected per dark sample. The light-vs-dark comparison in
%      the paper uses nights with at least 2 h of both phases.
%   TT (nightTrends_allGroups.xlsx): Cochran-Armitage trend of the still
%      fraction across the dark phase for every night with at least 3 dark
%      hours (z > 0: rest rises during the night), as printed by nightProfile.
%
%   Options: 'SampleS' 30 (seconds between drift samples), 'OutFolder' ''.
%   Check once that T4 and TT reproduce the tables of the paper.

    p = inputParser;
    p.addParameter('SampleS', 30);
    p.addParameter('OutFolder', '');
    p.parse(varargin{:});
    o = p.Results;

    T4 = table(); TT = table();
    for g = 1:numel(P)
        Q = P{g};
        K = Q.counts; N = Q.n; NS = Q.nSamples; DT = Q.detected; L = Q.lost;
        dk = Q.dark(:)'; lt = ~dk;
        iStill = 1; iSwim = size(K, 3);                  % classes: still, in place, drifting, swimming
        for f = 1:size(N, 1)
            nD = sum(N(f, dk)); nL = sum(N(f, lt));
            row = table(string(groups{g}), string(Q.names{f}), ...
                100 * sum(K(f, dk, iStill)) / max(nD, 1), 100 * sum(K(f, lt, iStill)) / max(nL, 1), ...
                100 * sum(K(f, dk, iSwim))  / max(nD, 1), 100 * sum(K(f, lt, iSwim))  / max(nL, 1), ...
                nD / max(sum(NS(f, dk)), 1), (nD + sum(L(f, dk))) / max(sum(NS(f, dk)), 1), ...
                sum(DT(f, dk)) / max(sum(NS(f, dk)), 1), ...
                sum(NS(f, dk)) * o.SampleS / 3600, sum(NS(f, lt)) * o.SampleS / 3600, ...
                'VariableNames', {'group', 'night', 'stillDarkPct', 'stillLightPct', 'swimDarkPct', ...
                                  'swimLightPct', 'followedPerDarkSample', 'detectedPerDarkSample', ...
                                  'candidatesPerDarkSample', 'darkHours', 'lightHours'});
            if nD == 0, row{1, 3:9} = NaN; end
            if nL == 0, row{1, [4 6]} = NaN; end
            T4 = [T4; row]; %#ok<AGROW>

            m = find(dk & N(f, :) > 0);
            if numel(m) >= 3
                [z, pz] = trendTest(K(f, m, iStill), N(f, m));
                TT = [TT; table(string(groups{g}), string(Q.names{f}), sum(NS(f, dk)) * o.SampleS / 3600, z, pz, ...
                      'VariableNames', {'group', 'night', 'darkHours', 'trendZ', 'p'})]; %#ok<AGROW>
            end
        end
    end
    if ~isempty(o.OutFolder)
        writetable(T4, fullfile(o.OutFolder, 'table4_allGroups.xlsx'));
        writetable(TT, fullfile(o.OutFolder, 'nightTrends_allGroups.xlsx'));
    end
    keep = T4.darkHours >= 2 & T4.lightHours >= 2;
    fprintf('Nights: %d; with >= 2 h of both phases: %d. Trend tests (>= 3 dark hours): %d, rising %d, falling %d (p < 0.05)\n', ...
        height(T4), nnz(keep), height(TT), nnz(TT.p < 0.05 & TT.trendZ > 0), nnz(TT.p < 0.05 & TT.trendZ < 0));
end

function [z, p] = trendTest(k, n)
% Cochran-Armitage trend test, scores 0, 1, 2, ... (as in nightProfile)
    k = k(:); n = n(:); s = (0:numel(k) - 1)';
    N = sum(n); pb = sum(k) / N;
    if pb == 0 || pb == 1, z = 0; p = 1; return; end
    T = sum(s .* (k - n * pb));
    V = pb * (1 - pb) * (sum(n .* s .^ 2) - sum(n .* s) ^ 2 / N);
    z = T / sqrt(V);
    p = erfc(abs(z) / sqrt(2));
end
