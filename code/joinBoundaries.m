function T = joinBoundaries(checkFolder, startTime)
%JOINBOUNDARIES  Per video of one checked session (batchJoinCheck /
%dedupAvi log): frames, share of new images, nominal vs real duration, and
%the change at the video's first image (= the jump from the end of the
%previous video). A pause or join between videos shows as a large boundary
%change; a video with more or fewer than 20% new images runs at another
%real rate, so its nominal 10-fps duration is wrong.
%
%   T = joinBoundaries('G:\Tadpoles\check\6-1_20190723_11-09', '2019-07-23 11:09:00')
%
%   Real clock times assume 2 new images per second and no pauses.
    L = load(fullfile(checkFolder, 'dedup_log.mat'));
    D = L.D; n = height(D);
    allD = [L.diffs{:}]; med = median(allD(isfinite(allD) & allD > L.opt.Threshold));
    st = NaN; if nargin > 1 && ~isempty(startTime), st = datenum(startTime, 'yyyy-mm-dd HH:MM:SS'); end
    nomMin = D.frames / 10 / 60; realMin = D.images / L.opt.NewRate / 60;
    nomStart = [0; cumsum(nomMin(1:end - 1))]; realStart = [0; cumsum(realMin(1:end - 1))];
    bnd = nan(n, 1);
    for k = 2:n
        d = L.diffs{k}; if ~isempty(d) && isfinite(d(1)), bnd(k) = d(1) / med; end
    end
    clk = repmat({''}, n, 1);
    if isfinite(st), for k = 1:n, clk{k} = datestr(st + realStart(k) / 1440, 'dd mmm HH:MM'); end, end
    T = table(D.video, D.frames, round(100 * D.keptFraction, 1), round(nomMin, 1), round(realMin, 1), ...
              round(realStart - nomStart, 1), round(bnd, 1), clk, ...
              'VariableNames', {'video', 'frames', 'newPct', 'nominalMin', 'realMin', 'realMinusNominalMin', 'boundaryXmedian', 'realStart'});
    disp(T)
    fprintf('Median change between new images: %.2f. A boundary of > ~5x the median, or any video not at ~20%% new images, deserves a look.\n', med);
    fprintf('Sum: nominal %.1f min, real %.1f min (difference %+.1f min)\n', sum(nomMin), sum(realMin), sum(realMin) - sum(nomMin));
end
