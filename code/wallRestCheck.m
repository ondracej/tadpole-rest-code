function C = wallRestCheck(A, varargin)
% WALLRESTCHECK  Two checks on a SLEAP session (output of sleapIndividuals):
%   1) Wall fit per video: did the jar move within the session, and is the
%      fitted wall the same distance outside the animals' ring in every video?
%   2) Shared rest spot: when the animals rest at the same part of the wall,
%      do they rest there together (huddling) or one after another at the
%      same place (a feature of the jar)? Saves frames with the animals marked.
%
%   C = wallRestCheck(A)
%   C = wallRestCheck(A, 'SpotDeg', 60, 'Phase', 'dark', 'OutDir', 'G:\...')
%
% Options
%   'SpotDeg'    centre of the shared rest spot, degrees (0 = right of the
%                centre in the image, 90 = below); default: found from the data
%   'SpotHalfDeg' half-width of the spot sector (default 30)
%   'Phase'      'dark', 'light' or 'all' for the rest-spot test (default 'all')
%   'TogetherMm' animals closer than this count as resting together (default 10)
%   'NShift'     shifted timelines for the null (default 200)
%   'Arena'      [cx cy R] px to measure against (default: fit over all videos)
%   'OutDir'     folder for the frames (default: folder of the first video)
%   'NFrames'    frames to save from the spot (default 3)

    p = inputParser;
    p.addParameter('SpotDeg', []);
    p.addParameter('SpotHalfDeg', 30);
    p.addParameter('Phase', 'all');
    p.addParameter('TogetherMm', 10);
    p.addParameter('NShift', 200);
    p.addParameter('Arena', []);
    p.addParameter('OutDir', '');
    p.addParameter('NFrames', 3);
    p.parse(varargin{:});
    opt = p.Results;

    b = A.blocks(1);
    t = b.t; X = b.X; Y = b.Y; lab = b.labels; nA = numel(lab);
    rest = b.rest; ph = b.ph;
    uf = 1 / A.pxPerMm;
    vs = A.videoStart(:); nV = numel(A.videos);
    vEnd = [vs(2:end); Inf];

    % ---------- 1) wall per video ------------------------------------------------
    fprintf('\nWALL FIT PER VIDEO (ring = where the animals'' centres usually are; wall = where the ring fades outward)\n');
    fprintf('  %-34s %7s %14s %9s %9s %9s %8s\n', 'video', 'samples', 'centre px', 'ring mm', 'wall mm', 'gap mm', 'near%');
    C.video = cell(nV, 1); C.fit = nan(nV, 5);
    if isempty(opt.Arena), [ax, ay, aR] = fitWall(X(:), Y(:)); else, ax = opt.Arena(1); ay = opt.Arena(2); aR = opt.Arena(3); end
    for k = 1:nV
        m = t >= vs(k) & t < vEnd(k);
        x = X(m, :); y = Y(m, :);
        [~, nm, ex] = fileparts(A.videos{k}); C.video{k} = [nm ex];
        if nnz(isfinite(x)) < 5000
            fprintf('  %-34s %7d   (too few positions in the analysed part)\n', [nm ex], nnz(isfinite(x)));
            continue
        end
        [cx, cy, R, Rp] = fitWall(x(:), y(:));
        rr = hypot(x - ax, y - ay);                               % against one common wall
        near = 100 * nnz(aR - rr < 5 / uf & isfinite(rr)) / nnz(isfinite(rr));
        C.fit(k, :) = [cx cy Rp * uf R * uf near];
        fprintf('  %-34s %7d   (%4.0f, %4.0f) %9.1f %9.1f %9.1f %7.0f%%\n', [nm ex], nnz(isfinite(x)), cx, cy, ...
                Rp * uf, R * uf, (R - Rp) * uf, near);
    end
    fprintf('  near%% = within 5 mm of one wall fitted over all these videos (%.1f mm radius).\n', aR * uf);
    fprintf('  Same jar, same place: centres within a few px and the same ring and wall radius in every video.\n');
    fprintf('  A larger gap between ring and wall in one video means its fit was pulled outward (e.g. stray\n');
    fprintf('  detections outside the jar), not that the animals moved inward.\n');

    % ---------- 2) shared rest spot ----------------------------------------------
    [cx, cy, R] = fitWall(X(:), Y(:));
    if ~isempty(opt.Arena), cx = opt.Arena(1); cy = opt.Arena(2); R = opt.Arena(3); end
    r = hypot(X - cx, Y - cy); th = atan2(Y - cy, X - cx);
    nearW = (R - r) < 5 / uf & isfinite(r);
    switch lower(opt.Phase)
        case 'all',   usePh = true(numel(t), 1);
        case 'dark',  usePh = ph(:) == 0;
        case 'light', usePh = ph(:) == 1;
    end
    R0 = rest & nearW & repmat(usePh, 1, nA);                                 % resting at the wall
    if isempty(opt.SpotDeg)
        z = exp(1i * th(R0)); spot = angle(mean(z));
    else
        spot = opt.SpotDeg * pi / 180;
    end
    inSpot = R0 & abs(angle(exp(1i * (th - spot)))) < opt.SpotHalfDeg * pi / 180;
    fprintf('\nSHARED REST SPOT at %.0f deg (+-%g deg), phase %s\n', mod(spot * 180 / pi, 360), opt.SpotHalfDeg, opt.Phase);
    restWall = sum(R0); inS = sum(inSpot);
    for a = 1:nA
        fprintf('  %-8s rest at the wall %5.1f min, in the spot %5.1f min (%3.0f%%; sector = %.0f%% of the wall)\n', ...
                lab{a}, restWall(a) * median(diff(t)) / 60, inS(a) * median(diff(t)) / 60, 100 * inS(a) / max(1, restWall(a)), ...
                100 * 2 * opt.SpotHalfDeg / 360);
    end

    % together or one after another?  For every pair: time both rest in the spot
    % at once, against the same with shifted timelines (1 = independent)
    n = sum(inSpot, 2);
    dt = median(diff(t));
    Sp = double(inSpot(usePh, :));                                 % shift within the chosen phase only
    J = (Sp' * Sp) / size(Sp, 1);                                  % observed joint fractions
    Jn = zeros(nA); Jall = zeros(opt.NShift, 1); obsAll = mean(J(triu(true(nA), 1)));
    for q = 1:opt.NShift
        S = Sp;
        for a = 1:nA
            sh = round((300 + rand * 1500) / dt) * sign(rand - 0.5);
            S(:, a) = circshift(Sp(:, a), sh);
        end
        Jq = (S' * S) / size(S, 1);
        Jn = Jn + Jq / opt.NShift;
        Jall(q) = mean(Jq(triu(true(nA), 1)));
    end
    up = triu(true(nA), 1);
    ratio = J(up) ./ Jn(up);
    fprintf('  Pairs resting in the spot at the same time (observed / shifted timelines; 1 = independent):\n');
    fprintf('    median ratio %.2f over %d pairs (range %.2f-%.2f); mean joint time %.1f%% vs %.1f%% shifted (p = %.3g)\n', ...
            median(ratio), numel(ratio), min(ratio), max(ratio), 100 * obsAll, 100 * mean(Jall), ...
            (1 + sum(Jall >= obsAll)) / (1 + opt.NShift));
    nU = n(usePh); nS = zeros(1, nA + 1);
    for k = 0:nA, nS(k + 1) = mean(nU == k); end
    fprintf('    animals in the spot at once (share of samples, 0..%d): %s\n', nA, sprintf('%.0f%% ', 100 * nS));
    dTog = pairClose(X, Y, inSpot) * uf;
    if ~isempty(dTog)
        fprintf('  when >= 2 are in the spot, nearest resting neighbour: median %.1f mm; within %g mm in %.0f%% of cases\n', ...
                median(dTog), opt.TogetherMm, 100 * mean(dTog < opt.TogetherMm));
    end
    fprintf('  Huddling: ratios well above 1 (they rest there at the same time) and neighbours a few mm apart.\n');
    fprintf('  A feature of the jar: ratios near 1 - each animal rests there, but not more often together than chance.\n');
    fprintf('  (Compare with the same output for the evening part, where the animals rested at different places.)\n');
    C.spotDeg = mod(spot * 180 / pi, 360); C.pairRatio = ratio; C.joint = [obsAll mean(Jall)];

    % ---------- frames -----------------------------------------------------------
    outDir = opt.OutDir; if isempty(outDir), outDir = fileparts(A.videos{1}); end
    [~, ord] = sort(n, 'descend');
    picks = []; minGap = 120;                                     % frames at least 2 min apart
    for i = ord(:)'
        if n(i) < 2, break; end
        if all(abs(t(i) - t(picks)) > minGap), picks(end + 1) = i; end %#ok<AGROW>
        if numel(picks) >= opt.NFrames, break; end
    end
    % plus one frame with no animal in the spot, to see the jar there
    empt = find(n == 0 & usePh, 1, 'last'); picks = [picks, empt];
    for j = 1:numel(picks)
        i = picks(j);
        k = find(vs <= t(i), 1, 'last');
        fr = min(A.videoFrames(k), max(1, round((t(i) - vs(k)) * A.videoFps(k)) + 1));
        try, img = readFrameSafe(A.videos{k}, fr); catch, continue; end
        f = figure('Color', 'w', 'Visible', 'off'); imshow(img, []); hold on
        a0 = linspace(0, 2 * pi, 200);
        plot(cx + R * cos(a0), cy + R * sin(a0), 'c-');
        aa = spot + [-1 1] * opt.SpotHalfDeg * pi / 180;
        plot(cx + [0 R * cos(aa(1))], cy + [0 R * sin(aa(1))], 'y--', cx + [0 R * cos(aa(2))], cy + [0 R * sin(aa(2))], 'y--');
        for a = 1:nA
            if ~isfinite(X(i, a)), continue; end
            c = 'r'; if rest(i, a), c = 'g'; end
            plot(X(i, a), Y(i, a), 'o', 'Color', c, 'MarkerSize', 10, 'LineWidth', 1.5);
            text(X(i, a) + 8, Y(i, a), strrep(lab{a}, 'track_', ''), 'Color', c, 'FontSize', 9);
        end
        [~, nm] = fileparts(A.videos{k});
        if isOctave, title(sprintf('frame %d', fr)); print(f, fullfile(outDir, sprintf('restSpot_%02d.png', j)), '-dpng'); close(f); continue; end
        title(sprintf('%s frame %d: %d resting in the spot (green = resting)', strrep(nm, '_', '\_'), fr, n(i)));
        fn = fullfile(outDir, sprintf('restSpot_%02d_%s_f%d.png', j, nm, fr));
        exportgraphics(f, fn); close(f);
        fprintf('  saved %s\n', fn);
    end
end


function d = pairClose(X, Y, inSpot)
% nearest other in-spot animal, for every animal in the spot at samples with >= 2
    d = [];
    idx = find(sum(inSpot, 2) >= 2);
    for i = idx(:)'
        a = find(inSpot(i, :));
        P = [X(i, a)', Y(i, a)'];
        D = hypot(P(:, 1) - P(:, 1)', P(:, 2) - P(:, 2)'); D(1:numel(a) + 1:end) = Inf;
        d = [d; min(D, [], 2)]; %#ok<AGROW>
    end
end


function [cx, cy, R, Rpath] = fitWall(x, y)
% same fit as sleapWall
    ok = isfinite(x) & isfinite(y); x = x(ok); y = y(ok);
    if numel(x) > 600000, i = round(linspace(1, numel(x), 600000)); x = x(i); y = y(i); end
    xs = sort(x); ys = sort(y); q = @(v, p) v(max(1, round(p * numel(v))));
    cx = (q(xs, 0.01) + q(xs, 0.99)) / 2; cy = (q(ys, 0.01) + q(ys, 0.99)) / 2;
    g = exp(-(-6:6) .^ 2 / (2 * 2 ^ 2)); g = g / sum(g);
    for it = 1:4
        a = atan2(y - cy, x - cx); r = hypot(x - cx, y - cy);
        rmax = ceil(q(sort(r), 0.999)) + 5;
        sec = min(72, floor((a + pi) / (2 * pi) * 72) + 1);
        ex = []; ey = []; px = []; py = [];
        for s = 1:72
            m = sec == s;
            if sum(m) < 200, continue; end
            h = accumarray(min(rmax, floor(r(m)) + 1), 1, [rmax 1])';
            h = conv(h, g, 'same');
            [pk, ip] = max(h);
            ie = find(h(ip:end) < 0.2 * pk, 1);
            if isempty(ie), continue; end
            re = ip + ie - 2; rp = ip - 1;
            am = angle(mean(exp(1i * a(m))));
            ex(end + 1) = cx + re * cos(am); ey(end + 1) = cy + re * sin(am); %#ok<AGROW>
            px(end + 1) = cx + rp * cos(am); py(end + 1) = cy + rp * sin(am); %#ok<AGROW>
        end
        [cx, cy, R] = kasa(ex, ey);
    end
    [~, ~, Rpath] = kasa(px, py);
end


function [cx, cy, R] = kasa(px, py)
    Am = [px(:), py(:), ones(numel(px), 1)];
    sol = Am \ (px(:) .^ 2 + py(:) .^ 2);
    cx = sol(1) / 2; cy = sol(2) / 2; R = sqrt(sol(3) + cx ^ 2 + cy ^ 2);
end


function o = isOctave
    o = exist('OCTAVE_VERSION', 'builtin') ~= 0;
end
