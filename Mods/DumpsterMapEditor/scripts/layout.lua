local layout = {}
local function check(row)
    local kind, id = row[1], row[2]
    assert(kind == 'actor' or kind == 'mesh' or kind == 'item' or kind == 'start', 'Unknown object type')
    assert(type(id) == 'string' and #id <= 1024 and id:match('^[%w_./ :%-]+$'), 'Invalid object name')
    if kind == 'mesh' then assert(id:match('^/Game/') or id:match('^/Engine/'), 'Unsupported asset') end
    if kind == 'start' then assert(id == 'player', 'Invalid start') end
    assert(#row == 11, 'Expected position, rotation and scale')
    for i = 3, 11 do
        local n = row[i]
        assert(type(n) == 'number' and math.abs(n) <= (i >= 9 and 1000 or 1e8), 'Invalid transform')
    end
end

function layout.encode(map, rows)
    assert(map:match('^[%w_./%-]+$') and #rows <= 512, 'Invalid level or too many objects')
    local out = {'[1,"' .. map .. '"'}
    for _, row in ipairs(rows) do
        check(row)
        out[#out+1] = ',\n["' .. row[1] .. '","' .. row[2] .. '",' .. table.concat(row, ',', 3) .. ']'
    end
    return table.concat(out) .. ']\n'
end

-- Only accept the flat JSON arrays emitted above. Never execute shared files.
function layout.decode(text, map)
    assert(text and #text <= 1048576, 'Empty or oversized file')
    local pos = 1
    local function take(pattern)
        local value, nextPos = text:match('^%s*(' .. pattern .. ')()', pos)
        assert(value, 'Invalid layout at byte ' .. pos)
        pos = nextPos
        return value
    end
    local function str() return take('"[%w_./ :%-]+"'):sub(2,-2) end
    take('%['); take('1'); take(','); assert(str() == map, 'Wrong level')
    local rows, seen = {}, {}
    while take('[,%]]') == ',' do
        assert(#rows < 512, 'Too many objects')
        take('%[')
        local kind = str(); take(',')
        local row = {kind, str()}
        for i = 3, 11 do
            take(','); row[i] = assert(tonumber(take('[%d%.eE+%-]+')), 'Invalid number')
        end
        take('%]'); check(row)
        if kind == 'actor' or kind == 'start' then
            assert(not seen[row[2]], 'Duplicate target')
            seen[row[2]] = true
        end
        rows[#rows+1] = row
    end
    assert(text:match('^%s*$', pos), 'Trailing data')
    return rows
end
return layout
