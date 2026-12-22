%% figEarphoneFrame.m
% One frame of group 3-A, night of 3-4 August (video 008), shown three ways:
%   A  dark frame as recorded
%   B  the same frame brightened (as used for SLEAP)
%   C  brightened frame with the SLEAP points (after the earphone filter);
%      detections removed by the filter are shown as red crosses
%
% FRAME is the frame number counted from 0, as in SLEAP and ffmpeg.
% (If you took 50418 from a MATLAB index, set FRAME = 50417.)

FRAME = 50418;
VID   = '008';

d3n    = 'G:\Tadpoles\3Tadpoles_perturbation\3Tadpoles_20190803_11-35\';
darkD  = [d3n 'Videos\Dark\'];                    % original dark videos
brD    = [darkD 'Brightened\'];                   % brightened copies
h5D    = [darkD 'H5_thr0.1_clean\'];              % tracks after the earphone filter
h5rawD = [darkD 'H5_thr0.1\'];                    % tracks before the filter (for removed detections)
outD   = [d3n 'Results\'];

pick = @(D) fullfile(D, getfield(dir(fullfile(D, ['*' VID '*'])), 'name'));  %#ok<GFLD>
vDark = pick(darkD);  vBr = pick(brD);  h5 = pick(h5D);
fprintf('dark: %s\nbright: %s\ntracks: %s\n', vDark, vBr, h5);

% ---- images (MATLAB counts from 1) ---------------------------------------
k = FRAME + 1;
imDark = read(VideoReader(vDark), k);
imBr   = read(VideoReader(vBr),   k);
if size(imDark, 3) == 3, imDark = rgb2gray(imDark); end
if size(imBr,   3) == 3, imBr   = rgb2gray(imBr);   end

% ---- SLEAP points ----------------------------------------------------------
P     = loadPts(h5, k);                           % nodes x 2 x tracks
names = cellstr(string(h5read(h5, '/node_names')));
names = strtrim(names);
iT = find(strcmpi(names, 'tectum'));
edges = [repmat(iT, numel(names) - 1, 1), setdiff(1:numel(names), iT)'];  % tectum to each other point

Praw = [];
if isfolder(h5rawD)
    Praw = loadPts(pick(h5rawD), k);
end

% ---- clock time ------------------------------------------------------------
t0 = datetime('2019-08-03 11:35:00') + hours(2 * (str2double(VID) - 1));   % 2-h videos from 001
tClock = t0 + seconds(FRAME / 10);                                         % stored at 10 frames/s
fprintf('Clock time of the frame: %s\n', datestr(tClock, 'dd mmm HH:MM:SS'));

% ---- figure (180 mm wide, JEB) ----------------------------------------------
fig = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 18 6.6]);
tl = tiledlayout(fig, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
cols = lines(size(P, 3));

ax = nexttile(tl); imshow(imDark, [], 'Parent', ax); letter(ax, 'A');
title(ax, 'As recorded', 'FontName', 'Arial', 'FontSize', 8, 'FontWeight', 'normal');

ax = nexttile(tl); imshow(imBr, 'Parent', ax); letter(ax, 'B');
title(ax, 'Brightened', 'FontName', 'Arial', 'FontSize', 8, 'FontWeight', 'normal');

ax = nexttile(tl); imshow(imBr, 'Parent', ax); hold(ax, 'on'); letter(ax, 'C');
title(ax, 'Brightened, SLEAP points', 'FontName', 'Arial', 'FontSize', 8, 'FontWeight', 'normal');
nFound = 0;
for j = 1:size(P, 3)
    xy = P(:, :, j);
    if all(isnan(xy(:))), continue; end
    nFound = nFound + 1;
    for e = 1:size(edges, 1)
        plot(ax, xy(edges(e, :), 1), xy(edges(e, :), 2), '-', 'Color', cols(j, :), 'LineWidth', 1);
    end
    plot(ax, xy(:, 1), xy(:, 2), 'o', 'MarkerSize', 3, 'MarkerFaceColor', cols(j, :), 'MarkerEdgeColor', 'none');
end
nRemoved = 0;
if ~isempty(Praw)                                  % detections present before the filter but not after
    for j = 1:size(Praw, 3)
        c = mean(Praw(:, :, j), 1, 'omitnan');
        if any(isnan(c)), continue; end
        kept = false;
        for i = 1:size(P, 3)
            ci = mean(P(:, :, i), 1, 'omitnan');
            if ~any(isnan(ci)) && norm(c - ci) < 2, kept = true; end
        end
        if ~kept
            plot(ax, c(1), c(2), 'x', 'Color', [0.85 0.1 0.1], 'MarkerSize', 7, 'LineWidth', 1.2);
            nRemoved = nRemoved + 1;
        end
    end
end
fprintf('Animals with SLEAP points: %d of 3; detections removed by the filter: %d\n', nFound, nRemoved);

set(findall(fig, '-property', 'FontName'), 'FontName', 'Arial');
if ~isfolder(outD), mkdir(outD); end
base = fullfile(outD, sprintf('FigS_earphoneFrame_%s_%d', VID, FRAME));
exportgraphics(fig, [base '.pdf'], 'ContentType', 'vector');
exportgraphics(fig, [base '.png'], 'Resolution', 600);
fprintf('Saved %s.pdf / .png\n', base);

% ---- helpers ----------------------------------------------------------------
function P = loadPts(h5, k)
    tr = h5read(h5, '/tracks');                    % frames x nodes x 2 x tracks
    P = reshape(tr(k, :, :, :), size(tr, 2), 2, size(tr, 4));
end

function letter(ax, s)
    text(ax, -0.02, 1.02, s, 'Units', 'normalized', 'FontName', 'Arial', 'FontSize', 12, ...
        'FontWeight', 'bold', 'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom');
end
