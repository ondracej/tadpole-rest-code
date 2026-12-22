function L = aviDir(spec)
%AVIDIR  The videos of one session, from the 'videos' column of the sheet.
%
%   spec can be
%     a folder                  every .avi in it
%     one .avi file             just that video
%     a pattern with *          e.g. D:\5Tadpoles\5Tadpoles_20190707*.avi
%     several of these, separated by ;
%   Spaces next to \ or / are ignored, and a file name without extension
%   gets .avi.
%   Returns a dir() struct (name, folder, ...) in natural order (2 before 10).
%   Files starting with ._ (macOS) are ignored.

    if isstring(spec), spec = char(spec); end
    parts = strtrim(strsplit(spec, ';'));
    parts = parts(~cellfun(@isempty, parts));
    L = [];
    for i = 1:numel(parts)
        p = regexprep(parts{i}, '\s*([\\/])\s*', '$1');   % no spaces next to \ or /
        if exist(p, 'dir')
            Li = dir(fullfile(p, '*.avi'));
        else
            [~, ~, ext] = fileparts(p);
            if isempty(ext) && ~any(p == '*'), p = [p '.avi']; end   % name given without .avi
            Li = dir(p);                              % a file or a pattern
            Li = Li(~[Li.isdir]);
            if isempty(Li), fprintf('  videos: nothing found for "%s"\n', parts{i}); end
        end
        if ~isempty(Li) && ~isfield(Li, 'folder')    % old MATLAB / Octave
            d = fileparts(p); if exist(p, 'dir'), d = p; end
            [Li.folder] = deal(d);
        end
        if isempty(L), L = Li; else, L = [L; Li(:)]; end %#ok<AGROW>
    end
    if isempty(L), L = struct('name', {}, 'folder', {}); return; end
    keep = ~strncmp({L.name}, '._', 2) & ~cellfun(@isempty, regexpi({L.name}, '\.avi$', 'once'));
    L = L(keep);
    full = fullfile({L.folder}, {L.name});
    [~, u] = unique(lower(full), 'stable'); L = L(sort(u));
    % natural order: compare names with every number padded to 10 digits
    key = cellfun(@natKey, lower({L.name}), 'UniformOutput', false);
    [~, o] = sort(key); L = L(o);
end


function k = natKey(s)
    [num, txt] = regexp(s, '\d+', 'match', 'split');
    k = txt{1};
    for i = 1:numel(num)
        k = [k, sprintf('%010d', str2double(num{i})), txt{i + 1}]; %#ok<AGROW>
    end
end
