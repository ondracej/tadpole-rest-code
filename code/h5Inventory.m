function T = h5Inventory(h5Folder, videos, outFile)
%H5INVENTORY  Which video each SLEAP .h5 file belongs to.
%
%   T = h5Inventory('G:\...\h5 folder')
%   T = h5Inventory('G:\...\h5 folder', 'G:\Tadpoles\6Tadpoles_Grp1\**\*.avi')
%   T = h5Inventory(h5Folder, videos, 'h5_inventory.xlsx')
%
%   Reads from every .h5 (searched recursively): the video path stored by
%   SLEAP, the number of frames, the nodes, and how many animals (instances)
%   SLEAP found per frame. With 'videos' (a folder, pattern, or several
%   separated by ;) each .h5 is matched to a video:
%     - by name: the stored video name, with SLEAP/decimation endings such
%       as _edit removed, equals a video's name
%     - frames: whether the .h5 has as many frames as that video (equal =
%       SLEAP ran on the original; fewer = decimated, a _kept.txt log is
%       needed); videos without a name match are listed with an equal frame
%       count as candidates
%   The table is written to an Excel file (default h5_inventory.xlsx in the
%   h5 folder).

    if nargin < 2, videos = ''; end
    if nargin < 3 || isempty(outFile), outFile = fullfile(h5Folder, 'h5_inventory.xlsx'); end
    files = findFiles(h5Folder, '.h5');
    fprintf('%d .h5 files in %s\n', numel(files), h5Folder);
    % videos to match against
    V = struct('name', {}, 'key', {}, 'path', {}, 'frames', {});
    if ~isempty(videos)
        L = aviDir(videos);
        for k = 1:numel(L)
            p = fullfile(L(k).folder, L(k).name);
            try, n = videoFrames(p); catch, n = NaN; end
            V(end + 1) = struct('name', L(k).name, 'key', nameKey(L(k).name), 'path', p, 'frames', n); %#ok<AGROW>
        end
        fprintf('%d videos to match against\n', numel(V));
    end
    rows = cell(numel(files), 10);
    for i = 1:numel(files)
        f = files{i};
        vp = ''; nodes = ''; nF = NaN; slots = NaN; med = NaN; full = NaN;
        try, vp = strjoin(readStrings(f, '/video_path'), ';'); catch, end
        try, nodes = strjoin(readStrings(f, '/node_names'), ', '); catch, end
        try
            tr = h5read(f, '/tracks');                % frames x nodes x 2 x slots
            nF = size(tr, 1); slots = size(tr, 4);
            x = squeeze(any(~isnan(tr(:, :, 1, :)), 2));
            if isvector(x), x = x(:); end
            per = sum(x, 2); med = median(per); full = mean(per == mode(per));
        catch
        end
        [~, hName] = fileparts(f);
        if isempty(vp), key = nameKey(regexprep(hName, '(\.predictions|\.analysis)+$', ''));
        else, key = nameKey(vp); end
        match = ''; frm = '';
        if ~isempty(V)
            j = find(strcmp({V.key}, key), 1);
            if ~isempty(j)
                match = V(j).path;
                if V(j).frames == nF, frm = 'same frames (original video)';
                elseif nF < V(j).frames, frm = sprintf('decimated (%d of %d frames): needs _kept.txt', nF, V(j).frames);
                else, frm = sprintf('MORE frames than the video (%d vs %d)', nF, V(j).frames); end
            else
                c = find([V.frames] == nF);
                if ~isempty(c), frm = ['no name match; same frame count as: ', strjoin({V(c).name}, ', ')];
                else, frm = 'no matching video'; end
            end
        end
        rows(i, :) = {f, vp, nF, slots, med, full, nodes, match, frm, key};
        [~, vpn, vpe] = fileparts(strrep(vp, '\', '/'));
        fprintf('  %-45s video: %-40s %7d frames, animals/frame %g (%.0f%%)  %s\n', [hName '.h5'], ...
                [vpn vpe], nF, med, 100 * full, frm);
    end
    T = cell2table(rows, 'VariableNames', {'h5File', 'storedVideoPath', 'frames', 'slots', ...
        'medianAnimalsPerFrame', 'fractionFramesWithMedian', 'nodes', 'matchedVideo', 'frameCheck', 'nameKey'});
    try
        writetable(T, outFile);
        fprintf('Saved %s\n', outFile);
    catch err
        fprintf('Could not write %s (%s)\n', outFile, err.message);
    end
end


function key = nameKey(p)
% video name without folder, extension and SLEAP / decimation endings
    p = strrep(char(p), '\', '/');
    [~, n] = fileparts(p);
    n = regexprep(n, '(\.predictions|\.analysis)+$', '');
    n = regexprep(n, '_edit$', '');
    key = lower(n);
end


function s = readStrings(file, ds)
    s = h5read(file, ds);
    if isstring(s), s = cellstr(s); end
    if ischar(s), s = cellstr(s); end
    s = cellfun(@(x) deblank(char(x(:)')), s, 'UniformOutput', false);
    s = s(:)';
end


function out = findFiles(folder, suffix)
    out = {};
    L = dir(folder);
    for i = 1:numel(L)
        if any(strcmp(L(i).name, {'.', '..'})), continue; end
        pth = fullfile(folder, L(i).name);
        if L(i).isdir
            out = [out, findFiles(pth, suffix)]; %#ok<AGROW>
        elseif numel(L(i).name) >= numel(suffix) && strcmpi(L(i).name(end - numel(suffix) + 1:end), suffix)
            out{end + 1} = pth; %#ok<AGROW>
        end
    end
end
