<#
    OZO-Customize-Windows-ISOs: the strict build.json validator (Windows tool).

    Written from contract/errors.md alone (revision 2). Phases 0 to 3, the
    outer part of build.json, and refusing kind linux; the windows part is
    still "any object" until its design (agents-documentation/windows-part-proposal.md)
    is approved. Targets Windows PowerShell 5.1 and PowerShell 7 (Desktop and
    Core). No ConvertFrom-Json: it matches keys without regard to case and
    hides duplicates, so phase 1 has its own tokenizer.

    Dot-source this file (. .\Source\OZOBuildJson.ps1) to get the functions.
    The entry points are Test-OZOBuildFolder (phases 0 to 3) and
    Test-OZOBuildJsonContent (phases 1 and 2 on given bytes); the phase
    functions ConvertFrom-OZOBuildJsonByte, Test-OZOBuildJsonDocument and
    Test-OZOBuildFolderFile are public too, so the tool can keep the parsed
    document. Every entry point writes OZO.BuildJsonError objects (Code,
    Pointer, Message), sorted as errors.md requires, and nothing when the
    input is valid.

    Every comparison of data is ordinal ([String]::Equals with
    StringComparison.Ordinal, or an Ordinal HashSet or Dictionary); never
    -eq, -ceq, -in, -contains, switch or @{} on data (errors.md, "Comparing
    and measuring strings"). -ceq appears only on the parser's own ASCII node
    kinds and token types.

    Copyright (C) 2026 Andy Lievertz. GPL-3.0-only (see LICENSE).
#>

Function ConvertTo-OZOAsciiLowerCase {
    <#
        .SYNOPSIS
        Folds A-Z to a-z and leaves every other character alone.
        .DESCRIPTION
        Hand-rolled ASCII case folding for BJ-KEY-CASE and the reserved-name rules of build.json. String.ToLowerInvariant() is not used because it also folds non-ASCII letters (U+0130 and, on PowerShell 7, U+212A KELVIN SIGN).
        .PARAMETER Value
        The string to fold.
        .EXAMPLE
        ConvertTo-OZOAsciiLowerCase -Value "SchemaVersion"
        Returns "schemaversion".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Value
    )
    Set-StrictMode -Version Latest
    $Characters = $Value.ToCharArray()
    # Iterate over the characters, folding only A-Z
    For ($Index = 0; $Index -lt $Characters.Length; $Index++) {
        $Code = [Int]$Characters[$Index]
        # Determine if the character is an ASCII capital letter
        If ($Code -ge 65 -and $Code -le 90) {
            # Capital letter; fold it
            $Characters[$Index] = [Char]($Code + 32)
        }
    }
    Return (New-Object -TypeName String -ArgumentList (, $Characters))
}

Function Test-OZOOrdinalEqual {
    <#
        .SYNOPSIS
        Compares two strings ordinally (code unit by code unit, nothing ignored or folded).
        .PARAMETER Left
        The first string.
        .PARAMETER Right
        The second string.
        .EXAMPLE
        Test-OZOOrdinalEqual -Left ("na" + [Char]0xAD + "me") -Right "name"
        Returns $false, where -ceq returns $true.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Left,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Right
    )
    Return [String]::Equals($Left, $Right, [System.StringComparison]::Ordinal)
}

Function Compare-OZOUtf8Ordinal {
    <#
        .SYNOPSIS
        Compares two strings by their UTF-8 bytes.
        .DESCRIPTION
        Returns a negative number, 0 or a positive number as Left sorts before, equal to or after Right, comparing UTF-8 bytes one by one (a prefix sorts first). This is the order of build.json error pointers; UTF-16 ordinal order differs from it once a string holds characters above U+FFFF.
        .PARAMETER Left
        The first string.
        .PARAMETER Right
        The second string.
        .EXAMPLE
        Compare-OZOUtf8Ordinal -Left "/linux/extraFiles/10" -Right "/linux/extraFiles/2"
        Returns a negative number.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Left,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Right
    )
    Set-StrictMode -Version Latest
    $LeftBytes = [System.Text.Encoding]::UTF8.GetBytes($Left)
    $RightBytes = [System.Text.Encoding]::UTF8.GetBytes($Right)
    $Shorter = [Math]::Min($LeftBytes.Length, $RightBytes.Length)
    # Iterate over the common length; the first differing byte decides
    For ($Index = 0; $Index -lt $Shorter; $Index++) {
        # Determine if the bytes differ
        If ($LeftBytes[$Index] -ne $RightBytes[$Index]) {
            # Bytes differ; return their difference
            Return ([Int32]$LeftBytes[$Index] - [Int32]$RightBytes[$Index])
        }
    }
    # Common part equal; the shorter sorts first
    Return ($LeftBytes.Length - $RightBytes.Length)
}

Function Test-OZOIntegerLexeme {
    <#
        .SYNOPSIS
        Determines if a JSON number lexeme is an integer as build.json defines it.
        .DESCRIPTION
        An integer field accepts only -?(0|[1-9][0-9]*); 1.0 and 1e0 are not integers (errors.md, "Numbers").
        .PARAMETER Lexeme
        The number exactly as written in the file.
        .EXAMPLE
        Test-OZOIntegerLexeme -Lexeme "1.0"
        Returns $false.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Lexeme
    )
    Return [Regex]::IsMatch($Lexeme, '\A-?(?:0|[1-9][0-9]*)\z')
}

Function Compare-OZOIntegerLexeme {
    <#
        .SYNOPSIS
        Compares an integer lexeme with a non-negative integer, by lexeme.
        .DESCRIPTION
        Compares without converting to [Int], [Long] or [Decimal], so a 5000-digit integer can't overflow (errors.md, "Numbers"). -0 is 0. Returns -1, 0 or 1 as the lexeme is below, equal to or above the limit.
        .PARAMETER Lexeme
        An integer lexeme, as accepted by Test-OZOIntegerLexeme.
        .PARAMETER Limit
        The value to compare with, written as digits with no sign and no leading zero.
        .EXAMPLE
        Compare-OZOIntegerLexeme -Lexeme "3600" -Limit "3599"
        Returns 1.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ Test-OZOIntegerLexeme -Lexeme $_ })][String]$Lexeme,
        [Parameter(Mandatory = $true)][ValidatePattern('\A(?:0|[1-9][0-9]*)\z', Options = 'None')][String]$Limit
    )
    Set-StrictMode -Version Latest
    # Determine if the lexeme is -0; -0 is the integer 0
    If ([String]::Equals($Lexeme, "-0", [System.StringComparison]::Ordinal) -eq $true) {
        # Negative zero; compare as 0
        $Lexeme = "0"
    }
    # Determine if the lexeme is negative; a negative integer is below any non-negative limit
    If ($Lexeme.StartsWith("-", [System.StringComparison]::Ordinal) -eq $true) {
        # Negative
        Return -1
    }
    # Determine if the lengths differ; with no leading zeros, more digits is larger
    If ($Lexeme.Length -ne $Limit.Length) {
        # Lengths differ; the longer is larger
        Return [Math]::Sign($Lexeme.Length - $Limit.Length)
    }
    # Same length; ordinal comparison of ASCII digits is numeric comparison
    Return [Math]::Sign([String]::CompareOrdinal($Lexeme, $Limit))
}

Function ConvertTo-OZOJsonPointerToken {
    <#
        .SYNOPSIS
        Escapes an object key for a JSON Pointer (RFC 6901): ~ becomes ~0 and / becomes ~1.
        .PARAMETER Key
        The decoded key.
        .EXAMPLE
        ConvertTo-OZOJsonPointerToken -Key "a/b~c"
        Returns "a~1b~0c".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Key
    )
    Return $Key.Replace("~", "~0").Replace("/", "~1")
}

Function Add-OZOBuildJsonError {
    <#
        .SYNOPSIS
        Adds one build.json error (code, pointer, message) to a list.
        .PARAMETER List
        The list to add to.
        .PARAMETER Code
        The error code from errors.md.
        .PARAMETER Pointer
        The JSON Pointer the error is reported at ("" is the whole file).
        .PARAMETER Message
        A message for people; its wording is not part of the contract.
        .EXAMPLE
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "" -Message "The root must be an object."
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$List,
        [Parameter(Mandatory = $true)][ValidatePattern('\ABJ-[A-Z0-9-]+\z', Options = 'None')][String]$Code,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Message
    )
    $List.Add([PSCustomObject]@{
            PSTypeName = "OZO.BuildJsonError"
            Code       = $Code
            Pointer    = $Pointer
            Message    = $Message
        })
}

Function Get-OZOSortedBuildJsonError {
    <#
        .SYNOPSIS
        Removes duplicate build.json errors and sorts them as errors.md requires.
        .DESCRIPTION
        Keeps one error per (code, pointer) pair, the first seen, and sorts by the pointer's UTF-8 bytes, then by code compared as ASCII. Sort-Object is not used: it compares strings with the current culture. Writes the errors to the pipeline.
        .PARAMETER List
        The errors to sort.
        .EXAMPLE
        Get-OZOSortedBuildJsonError -List $Errors
        Writes the errors without duplicates, in contract order.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$List
    )
    Set-StrictMode -Version Latest
    $Seen = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    $Unique = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Iterate over the errors, keeping the first of each (code, pointer) pair
    ForEach ($BuildJsonError in $List) {
        # Determine if this pair is new; NUL can't occur in a code, so it separates the two parts
        If ($Seen.Add($BuildJsonError.Code + [Char]0 + $BuildJsonError.Pointer) -eq $true) {
            # New pair; keep it
            $Unique.Add($BuildJsonError)
        }
    }
    # Sort with an insertion sort (stable; the lists are short)
    For ($Outer = 1; $Outer -lt $Unique.Count; $Outer++) {
        $Current = $Unique[$Outer]
        $Inner = $Outer - 1
        While ($Inner -ge 0) {
            $Order = Compare-OZOUtf8Ordinal -Left $Unique[$Inner].Pointer -Right $Current.Pointer
            # Determine if the pointers tie; then the code decides
            If ($Order -eq 0) {
                # Same pointer; codes are ASCII, so ordinal order is ASCII order
                $Order = [String]::CompareOrdinal($Unique[$Inner].Code, $Current.Code)
            }
            # Determine if the earlier item sorts after the current one
            If ($Order -le 0) {
                # In order; stop shifting
                Break
            }
            $Unique[$Inner + 1] = $Unique[$Inner]
            $Inner--
        }
        $Unique[$Inner + 1] = $Current
    }
    # Iterate over the sorted errors, writing each to the pipeline
    ForEach ($BuildJsonError in $Unique) {
        Write-Output -InputObject $BuildJsonError
    }
}

Function Measure-OZOJsonDepth {
    <#
        .SYNOPSIS
        Measures the nesting depth of JSON text before it is parsed (BJ-TOO-DEEP).
        .DESCRIPTION
        Scans left to right as errors.md defines: outside strings, [ and { add 1 and ] and } subtract 1 (never below 0); a string starts at a double quote, a backslash inside it skips the next character, and it ends at the next double quote (an unterminated string runs to the end). Returns the highest count; the root object is depth 1. One regular-expression pass finds the characters that matter.
        .PARAMETER Text
        The decoded text, without its BOM.
        .EXAMPLE
        Measure-OZOJsonDepth -Text '{"a":[1]}'
        Returns 2.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text
    )
    Set-StrictMode -Version Latest
    $Depth = 0
    $Highest = 0
    $InString = $false
    $SkipAt = -1
    # Iterate over every backslash, double quote and bracket, in order
    ForEach ($Found in [Regex]::Matches($Text, '[\\"\[\]{}]')) {
        $Character = $Found.Value
        # Determine if this character was escaped by the backslash before it
        If ($Found.Index -eq $SkipAt) {
            # Escaped; skip it
            Continue
        }
        # Determine if the scan is inside a string
        If ($InString -eq $true) {
            # Inside a string; a backslash skips the next character and a quote ends the string
            If ([String]::Equals($Character, "\", [System.StringComparison]::Ordinal) -eq $true) {
                $SkipAt = $Found.Index + 1
            }
            ElseIf ([String]::Equals($Character, '"', [System.StringComparison]::Ordinal) -eq $true) {
                $InString = $false
            }
            Continue
        }
        # Outside a string; determine what the character does
        If ([String]::Equals($Character, '"', [System.StringComparison]::Ordinal) -eq $true) {
            # A string starts
            $InString = $true
        }
        ElseIf ([String]::Equals($Character, "[", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Character, "{", [System.StringComparison]::Ordinal) -eq $true) {
            # Opening bracket; one level deeper
            $Depth++
            # Determine if this is the deepest so far
            If ($Depth -gt $Highest) {
                # Deepest; remember it
                $Highest = $Depth
            }
        }
        ElseIf ([String]::Equals($Character, "]", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Character, "}", [System.StringComparison]::Ordinal) -eq $true) {
            # Closing bracket; one level up, never below 0
            If ($Depth -gt 0) {
                $Depth--
            }
        }
        # A backslash outside a string is just an invalid character; the parser refuses it
    }
    Return $Highest
}

Function ConvertFrom-OZOJsonStringToken {
    <#
        .SYNOPSIS
        Decodes one JSON string token (quotes included) and refuses an unpaired surrogate.
        .DESCRIPTION
        The token has already matched the tokenizer's string pattern, so its escapes are well formed. Throws System.FormatException when the decoded value holds an unpaired surrogate, such as "\ud800" (BJ-SYNTAX).
        .PARAMETER Token
        The string token as written, with its quotes.
        .EXAMPLE
        ConvertFrom-OZOJsonStringToken -Token '"n\u0061me"'
        Returns "name".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Token
    )
    Set-StrictMode -Version Latest
    $Inner = $Token.Substring(1, $Token.Length - 2)
    # Determine if the token has any escape
    If ($Inner.IndexOf([Char]92) -ge 0) {
        # Escapes; replace each with the character it stands for
        $Evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
            Param ($Escape)
            # Determine if this is a \u escape
            If ($Escape.Groups[1].Success -eq $true) {
                # \u escape; one UTF-16 code unit
                Return [String][Char][Convert]::ToInt32($Escape.Groups[1].Value, 16)
            }
            # Single-character escape; map it
            $Letter = $Escape.Groups[2].Value
            $Index = 'bfnrt"\/'.IndexOf($Letter, [System.StringComparison]::Ordinal)
            Return [String]([Char[]]@([Char]8, [Char]12, [Char]10, [Char]13, [Char]9, [Char]34, [Char]92, [Char]47))[$Index]
        }
        $Inner = [Regex]::Replace($Inner, '\\(?:u([0-9A-Fa-f]{4})|(["\\/bfnrt]))', $Evaluator)
    }
    # Determine if the value holds an unpaired surrogate (only an escape can create one, as the bytes were strict UTF-8)
    If ([Regex]::IsMatch($Inner, '[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]') -eq $true) {
        # Unpaired surrogate; a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A \u escape leaves an unpaired surrogate.")
    }
    Return $Inner
}

Function Read-OZOJsonValue {
    <#
        .SYNOPSIS
        Reads one JSON value from the token list (the parser's recursive step).
        .DESCRIPTION
        Internal to ConvertFrom-OZOBuildJsonByte. Advances State.Index past the value and returns a node: a PSCustomObject (PSTypeName OZO.JsonNode) with Kind (object, array, string, number, true, false or null), Value (the decoded string, or the number's lexeme), Keys (object keys in file order), Members (an Ordinal dictionary of key to node) and Items (array items). Records every duplicate key's pointer in State.Duplicates. Throws System.FormatException on a syntax error.
        .PARAMETER State
        The parser state: Types, Texts, Index, Count and Duplicates.
        .PARAMETER Pointer
        The JSON Pointer of the value being read.
        .EXAMPLE
        Read-OZOJsonValue -State $State -Pointer ""
        .OUTPUTS
        OZO.JsonNode
    #>
    # A simple function, not an advanced one: it runs once per value, and parameter binding was most of the cost of a 64 KB file
    [OutputType("OZO.JsonNode")]
    Param (
        [PSCustomObject]$State,
        [String]$Pointer
    )
    # Determine if the tokens ran out where a value should start
    If ($State.Index -ge $State.Count) {
        # No value; a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A value was expected at the end of the text.")
    }
    $Type = $State.Types[$State.Index]
    $Text = $State.Texts[$State.Index]
    $State.Index++
    $Node = [PSCustomObject]@{
        PSTypeName = "OZO.JsonNode"
        Kind       = ""
        Value      = $null
        Keys       = $null
        Members    = $null
        Items      = $null
    }
    # Determine what the token starts (token types are the tokenizer's own ASCII names)
    If ($Type -ceq "{") {
        # An object; read its members
        $Node.Kind = "object"
        $Node.Keys = New-Object -TypeName "System.Collections.Generic.List[String]"
        $Node.Members = New-Object -TypeName "System.Collections.Generic.Dictionary[String,Object]" -ArgumentList ([System.StringComparer]::Ordinal)
        # Determine if the object is empty
        If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "}") {
            # Empty object
            $State.Index++
            Return $Node
        }
        While ($true) {
            # Determine if a key follows
            If ($State.Index -ge $State.Count -or $State.Types[$State.Index] -cne "string") {
                # No key (a trailing comma, a bare word or the end of the text); a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "An object key was expected.")
            }
            $Key = ConvertFrom-OZOJsonStringToken -Token $State.Texts[$State.Index]
            $State.Index++
            # Determine if a colon follows the key
            If ($State.Index -ge $State.Count -or $State.Types[$State.Index] -cne ":") {
                # No colon; a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A colon was expected after an object key.")
            }
            $State.Index++
            $ChildPointer = $Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)
            $Child = Read-OZOJsonValue -State $State -Pointer $ChildPointer
            # Determine if the key was seen before in this object (ordinal, after decoding escapes)
            If ($Node.Members.ContainsKey($Key) -eq $true) {
                # Duplicate key; record it and keep the first value (the document is refused anyway)
                $State.Duplicates.Add($ChildPointer)
            }
            Else {
                # New key; keep it in file order
                $Node.Keys.Add($Key)
                $Node.Members.Add($Key, $Child)
            }
            # Determine if the object continues or ends
            If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq ",") {
                # Another member follows
                $State.Index++
            }
            ElseIf ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "}") {
                # End of the object
                $State.Index++
                Return $Node
            }
            Else {
                # Anything else; a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A comma or closing brace was expected.")
            }
        }
    }
    ElseIf ($Type -ceq "[") {
        # An array; read its items
        $Node.Kind = "array"
        $Node.Items = New-Object -TypeName "System.Collections.Generic.List[Object]"
        # Determine if the array is empty
        If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "]") {
            # Empty array
            $State.Index++
            Return $Node
        }
        While ($true) {
            $Item = Read-OZOJsonValue -State $State -Pointer ($Pointer + "/" + $Node.Items.Count)
            $Node.Items.Add($Item)
            # Determine if the array continues or ends
            If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq ",") {
                # Another item follows
                $State.Index++
            }
            ElseIf ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "]") {
                # End of the array
                $State.Index++
                Return $Node
            }
            Else {
                # Anything else, such as the 1 after 0 in [01]; a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A comma or closing bracket was expected.")
            }
        }
    }
    ElseIf ($Type -ceq "string") {
        # A string; decode it
        $Node.Kind = "string"
        $Node.Value = ConvertFrom-OZOJsonStringToken -Token $Text
    }
    ElseIf ($Type -ceq "number") {
        # A number; keep its lexeme
        $Node.Kind = "number"
        $Node.Value = $Text
    }
    ElseIf ($Type -ceq "literal") {
        # true, false or null; the token text is the kind
        $Node.Kind = $Text
    }
    Else {
        # No value starts here (a closing bracket, a colon, a comma or an invalid character); a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A value was expected.")
    }
    Return $Node
}

Function ConvertFrom-OZOBuildJsonByte {
    <#
        .SYNOPSIS
        Runs phase 1 of build.json validation (bytes and JSON) and returns the parsed document.
        .DESCRIPTION
        Checks, in this order, and stops at the first that fails (pointer ""): BJ-TOO-LARGE (over 65536 bytes), BJ-ENCODING (not strict UTF-8 after removing one BOM), BJ-TOO-DEEP (nesting over 16), BJ-SYNTAX, BJ-TRAILING-DATA (anything but whitespace after the longest valid root value) and BJ-DUPLICATE-KEY (every duplicate, at its pointer). Numbers keep their lexemes and keys are kept exactly. Returns a PSCustomObject (PSTypeName OZO.BuildJsonParseResult) with Document (the root OZO.JsonNode, or $null when there are errors) and Errors (a list of OZO.BuildJsonError, sorted).
        .PARAMETER Bytes
        The file's bytes.
        .EXAMPLE
        $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes ([System.IO.File]::ReadAllBytes("C:\Builds\Example\build.json"))
        .OUTPUTS
        OZO.BuildJsonParseResult
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonParseResult")]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Byte[]]$Bytes
    )
    Set-StrictMode -Version Latest
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Result = [PSCustomObject]@{
        PSTypeName = "OZO.BuildJsonParseResult"
        Document   = $null
        Errors     = $Errors
    }
    # Determine if the file is too large (the BOM counts)
    If ($Bytes.Length -gt 65536) {
        # Too large; stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TOO-LARGE" -Pointer "" -Message ("The file has more than 65536 bytes.")
        Return $Result
    }
    # Remove one leading UTF-8 BOM; a second one is not whitespace and fails as BJ-SYNTAX
    $Start = 0
    # Determine if the bytes start with a UTF-8 BOM
    If ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) {
        # BOM; skip it
        $Start = 3
    }
    # Decode strictly: the encoding throws on invalid bytes, overlong forms and encoded surrogates
    $Strict = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false, $true
    Try {
        $Text = $Strict.GetString($Bytes, $Start, $Bytes.Length - $Start)
    }
    Catch [System.Text.DecoderFallbackException] {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-ENCODING" -Pointer "" -Message ("The file is not valid UTF-8: " + $_.Exception.Message)
        Return $Result
    }
    Catch {
        # A .NET method's exception arrives wrapped; determine if the inner one is a decoding failure
        If ($_.Exception.GetBaseException() -is [System.Text.DecoderFallbackException]) {
            # Decoding failure
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENCODING" -Pointer "" -Message ("The file is not valid UTF-8: " + $_.Exception.GetBaseException().Message)
            Return $Result
        }
        Throw
    }
    # Determine if the nesting is too deep (measured before parsing)
    If ((Measure-OZOJsonDepth -Text $Text) -gt 16) {
        # Too deep; stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TOO-DEEP" -Pointer "" -Message "The nesting depth is over 16."
        Return $Result
    }
    # Tokenize in one pass (Regex.Match with a start offset is quadratic on PowerShell 7.6); whitespace is only space, tab, LF and CR
    $TokenPattern = '(?<ws>[ \t\n\r]+)|(?<string>"(?>[^"\\\x00-\x1F]+|\\["\\/bfnrt]|\\u[0-9A-Fa-f]{4})*")|(?<number>-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)|(?<literal>true|false|null)|(?<punct>[{}\[\]:,])|(?<bad>[\s\S])'
    $Types = New-Object -TypeName "System.Collections.Generic.List[String]"
    $Texts = New-Object -TypeName "System.Collections.Generic.List[String]"
    # Iterate over the tokens, keeping all but whitespace
    ForEach ($Token in [Regex]::Matches($Text, $TokenPattern)) {
        # Determine the token's type
        If ($Token.Groups["ws"].Success -eq $true) {
            Continue
        }
        ElseIf ($Token.Groups["string"].Success -eq $true) {
            $Types.Add("string")
        }
        ElseIf ($Token.Groups["number"].Success -eq $true) {
            $Types.Add("number")
        }
        ElseIf ($Token.Groups["literal"].Success -eq $true) {
            $Types.Add("literal")
        }
        ElseIf ($Token.Groups["punct"].Success -eq $true) {
            # Punctuation is its own type
            $Types.Add($Token.Value)
        }
        Else {
            $Types.Add("bad")
        }
        $Texts.Add($Token.Value)
    }
    $State = [PSCustomObject]@{
        Types      = $Types
        Texts      = $Texts
        Index      = 0
        Count      = $Types.Count
        Duplicates = (New-Object -TypeName "System.Collections.Generic.List[String]")
    }
    Try {
        $Document = Read-OZOJsonValue -State $State -Pointer ""
    }
    Catch {
        # Determine if the parser refused the text (a FormatException, possibly wrapped)
        If ($_.Exception.GetBaseException() -is [System.FormatException]) {
            # Syntax error; stop
            Add-OZOBuildJsonError -List $Errors -Code "BJ-SYNTAX" -Pointer "" -Message ("The file is not valid JSON: " + $_.Exception.GetBaseException().Message)
            Return $Result
        }
        Throw
    }
    # Determine if anything but whitespace follows the root value
    If ($State.Index -lt $State.Count) {
        # Trailing data; stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TRAILING-DATA" -Pointer "" -Message "Something follows the JSON value."
        Return $Result
    }
    # Determine if any object had a duplicate key
    If ($State.Duplicates.Count -gt 0) {
        # Duplicates; report each and stop
        ForEach ($Duplicate in $State.Duplicates) {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-DUPLICATE-KEY" -Pointer $Duplicate -Message "This key appears more than once in its object."
        }
        $Sorted = New-Object -TypeName "System.Collections.Generic.List[Object]"
        ForEach ($BuildJsonError in @(Get-OZOSortedBuildJsonError -List $Errors)) {
            $Sorted.Add($BuildJsonError)
        }
        $Result.Errors = $Sorted
        Return $Result
    }
    $Result.Document = $Document
    Return $Result
}

Function Get-OZOJsonMember {
    <#
        .SYNOPSIS
        Returns an object node's member by its exact key (ordinal), or $null.
        .PARAMETER Node
        An object node.
        .PARAMETER Key
        The exact key.
        .EXAMPLE
        Get-OZOJsonMember -Node $Document -Key "kind"
        .OUTPUTS
        OZO.JsonNode
    #>
    [CmdletBinding()]
    [OutputType("OZO.JsonNode")]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key
    )
    $Member = $null
    # Determine if the key is present exactly
    If ($Node.Members.TryGetValue($Key, [Ref]$Member) -eq $true) {
        # Present
        Return $Member
    }
    Return $null
}

Function Test-OZOJsonKeyVariant {
    <#
        .SYNOPSIS
        Determines if an object has a key that equals a defined key under ASCII case folding but is not that key.
        .PARAMETER Node
        An object node.
        .PARAMETER Key
        The defined key.
        .EXAMPLE
        Test-OZOJsonKeyVariant -Node $Document -Key "name"
        Returns $true when the object has "Name" or "NAME".
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key
    )
    $Folded = ConvertTo-OZOAsciiLowerCase -Value $Key
    # Iterate over the object's keys
    ForEach ($Present in $Node.Keys) {
        # Determine if this key is a case variant: equal after folding, different before
        If ([String]::Equals((ConvertTo-OZOAsciiLowerCase -Value $Present), $Folded, [System.StringComparison]::Ordinal) -eq $true -and [String]::Equals($Present, $Key, [System.StringComparison]::Ordinal) -eq $false) {
            # Case variant
            Return $true
        }
    }
    Return $false
}

Function Test-OZOJsonObjectKey {
    <#
        .SYNOPSIS
        Checks every key of an object against the keys defined at that place (gating rule 3).
        .DESCRIPTION
        Each key is exact, BJ-KEY-CASE (equal to a defined key under ASCII case folding only) or BJ-UNKNOWN-KEY, reported at the key's own pointer.
        .PARAMETER Node
        An object node.
        .PARAMETER Pointer
        The object's pointer.
        .PARAMETER Defined
        The keys defined at that place.
        .PARAMETER Errors
        The list to add errors to.
        .EXAMPLE
        Test-OZOJsonObjectKey -Node $Source -Pointer "/source" -Defined "verify", "release" -Errors $Errors
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][String[]]$Defined,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    $Exact = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    $Folded = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    ForEach ($Key in $Defined) {
        [Void]$Exact.Add($Key)
        [Void]$Folded.Add((ConvertTo-OZOAsciiLowerCase -Value $Key))
    }
    # Iterate over the object's keys in file order
    ForEach ($Key in $Node.Keys) {
        $KeyPointer = $Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)
        # Determine if the key is defined exactly, a case variant, or unknown
        If ($Exact.Contains($Key) -eq $true) {
            # Defined
            Continue
        }
        ElseIf ($Folded.Contains((ConvertTo-OZOAsciiLowerCase -Value $Key)) -eq $true) {
            # Case variant of a defined key
            Add-OZOBuildJsonError -List $Errors -Code "BJ-KEY-CASE" -Pointer $KeyPointer -Message "This key differs from a defined key only in case; keys are case-sensitive."
        }
        Else {
            # Unknown key
            Add-OZOBuildJsonError -List $Errors -Code "BJ-UNKNOWN-KEY" -Pointer $KeyPointer -Message "This key is not defined here."
        }
    }
}

Function Test-OZOJsonRequiredKey {
    <#
        .SYNOPSIS
        Reports BJ-MISSING-KEY when a required key is absent and no case variant of it is present.
        .PARAMETER Node
        An object node.
        .PARAMETER Pointer
        The object's pointer.
        .PARAMETER Key
        The required key.
        .PARAMETER Errors
        The list to add errors to.
        .EXAMPLE
        Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "name" -Errors $Errors
        Returns $true when the key is present exactly.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the key is present exactly
    If ($Node.Members.ContainsKey($Key) -eq $true) {
        # Present
        Return $true
    }
    # Determine if a case variant stands in for it (already BJ-KEY-CASE; not also missing)
    If ((Test-OZOJsonKeyVariant -Node $Node -Key $Key) -eq $false) {
        # Truly missing
        Add-OZOBuildJsonError -List $Errors -Code "BJ-MISSING-KEY" -Pointer ($Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)) -Message ("The required key " + $Key + " is missing.")
    }
    Return $false
}

Function Test-OZOJsonStringValue {
    <#
        .SYNOPSIS
        Checks a string value's type, UTF-8 byte length and full-match pattern (BJ-TYPE, BJ-PATTERN).
        .DESCRIPTION
        The length limit is checked before the pattern, in UTF-8 bytes. The pattern is a bare body matched as '\A(?:body)\z', case-sensitive, so $ can't match before a final newline.
        .PARAMETER Node
        The value's node.
        .PARAMETER Pointer
        The value's pointer.
        .PARAMETER Pattern
        The bare pattern body (ASCII classes only).
        .PARAMETER MaxBytes
        The length limit in UTF-8 bytes.
        .PARAMETER Errors
        The list to add errors to.
        .EXAMPLE
        Test-OZOJsonStringValue -Node $Name -Pointer "/name" -Pattern '[a-z0-9][a-z0-9._-]{0,63}' -MaxBytes 64 -Errors $Errors
        Returns $true when the value is valid.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Pattern,
        [Parameter(Mandatory = $true)][ValidateRange(1, 65536)][Int32]$MaxBytes,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the value is a string
    If ($Node.Kind -cne "string") {
        # Wrong type (null included)
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer $Pointer -Message "This value must be a string."
        Return $false
    }
    # Determine if the value is within its length limit and matches its pattern
    If ([System.Text.Encoding]::UTF8.GetByteCount([String]$Node.Value) -gt $MaxBytes -or [Regex]::IsMatch([String]$Node.Value, '\A(?:' + $Pattern + ')\z') -eq $false) {
        # Too long or not matching
        Add-OZOBuildJsonError -List $Errors -Code "BJ-PATTERN" -Pointer $Pointer -Message ("This value is longer than " + $MaxBytes + " bytes or doesn't match its pattern.")
        Return $false
    }
    Return $true
}

Function Get-OZOBuildPathError {
    <#
        .SYNOPSIS
        Decides the one lexical error code of a build-folder path, or $null if it has none.
        .DESCRIPTION
        In the order errors.md gives: empty or over 255 UTF-8 bytes (BJ-PATH-CHARS); BJ-PATH-ABSOLUTE (starts with / or \, or a drive letter and colon); BJ-PATH-TRAVERSAL (a .. segment, splitting on / and \); BJ-PATH-DEVICE (a segment whose part before its first dot, ASCII case-folded, is a DOS device name); then the rest of BJ-PATH-CHARS (\, :, an empty, . or over-64-byte segment, or a segment not matching the segment pattern).
        .PARAMETER Path
        The path as written in build.json.
        .EXAMPLE
        Get-OZOBuildPathError -Path "x\con"
        Returns "BJ-PATH-DEVICE".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path
    )
    Set-StrictMode -Version Latest
    $Length = [System.Text.Encoding]::UTF8.GetByteCount($Path)
    # Determine if the path is empty or too long
    If ($Length -eq 0 -or $Length -gt 255) {
        Return "BJ-PATH-CHARS"
    }
    # Determine if the path is absolute: a leading slash or backslash (UNC included), or an ASCII drive letter and colon
    If ([Regex]::IsMatch($Path, '\A(?:[/\\]|[A-Za-z]:)') -eq $true) {
        Return "BJ-PATH-ABSOLUTE"
    }
    $Segments = [Regex]::Split($Path, '[/\\]')
    # Iterate over the segments, looking for ..
    ForEach ($Segment in $Segments) {
        # Determine if the segment is ..
        If ([String]::Equals($Segment, "..", [System.StringComparison]::Ordinal) -eq $true) {
            Return "BJ-PATH-TRAVERSAL"
        }
    }
    $Devices = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    ForEach ($Device in @("con", "prn", "aux", "nul")) {
        [Void]$Devices.Add($Device)
    }
    For ($Digit = 0; $Digit -le 9; $Digit++) {
        [Void]$Devices.Add("com" + $Digit)
        [Void]$Devices.Add("lpt" + $Digit)
    }
    # Iterate over the segments, looking for device names
    ForEach ($Segment in $Segments) {
        $Dot = $Segment.IndexOf(".", [System.StringComparison]::Ordinal)
        $Stem = $Segment
        # Determine if the segment has a dot; the device name is the part before the first one
        If ($Dot -ge 0) {
            $Stem = $Segment.Substring(0, $Dot)
        }
        # Determine if the stem, ASCII case-folded, is a device name
        If ($Devices.Contains((ConvertTo-OZOAsciiLowerCase -Value $Stem)) -eq $true) {
            Return "BJ-PATH-DEVICE"
        }
    }
    # Determine if the path holds a backslash or a colon
    If ($Path.IndexOf([Char]92) -ge 0 -or $Path.IndexOf([Char]58) -ge 0) {
        Return "BJ-PATH-CHARS"
    }
    # Iterate over the segments, checking each one's form
    ForEach ($Segment in $Segments) {
        # Determine if the segment is empty, ., over 64 bytes or not matching the segment pattern
        If ($Segment.Length -eq 0 -or [String]::Equals($Segment, ".", [System.StringComparison]::Ordinal) -eq $true -or [System.Text.Encoding]::UTF8.GetByteCount($Segment) -gt 64 -or [Regex]::IsMatch($Segment, '\A(?:[A-Za-z0-9_](?:[A-Za-z0-9._ -]{0,62}[A-Za-z0-9_-])?)\z') -eq $false) {
            Return "BJ-PATH-CHARS"
        }
    }
    Return $null
}

Function Test-OZOBuildPathValue {
    <#
        .SYNOPSIS
        Checks a build-folder path value (BJ-TYPE, then its one path code).
        .PARAMETER Node
        The value's node.
        .PARAMETER Pointer
        The value's pointer.
        .PARAMETER Errors
        The list to add errors to.
        .EXAMPLE
        Test-OZOBuildPathValue -Node $File -Pointer "/source/file" -Errors $Errors
        Returns $true when the path is valid.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the value is a string
    If ($Node.Kind -cne "string") {
        # Wrong type
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer $Pointer -Message "This path must be a string."
        Return $false
    }
    $Code = Get-OZOBuildPathError -Path ([String]$Node.Value)
    # Determine if the path has an error
    If ($null -ne $Code) {
        # Path error
        Add-OZOBuildJsonError -List $Errors -Code $Code -Pointer $Pointer -Message "This build-folder path is not allowed: it must be relative, inside the build folder, with forward slashes and plain ASCII names."
        Return $false
    }
    Return $true
}

Function Test-OZOBuildJsonSource {
    <#
        .SYNOPSIS
        Checks build.json's source object (gating rule 6, and BJ-NOT-FOR-KIND).
        .DESCRIPTION
        verify is checked first, on its own. With a valid verify, keys of the other form are BJ-CONFLICT (values not checked) and the form's required key may be missing; with verify missing or invalid, each present key's value is checked on its own. Then, when kind is valid and is windows, a download verify is BJ-NOT-FOR-KIND. The image-dependent source rules (gating rule 7) need linux.image, so the Windows tool never reports them.
        .PARAMETER Node
        The source node.
        .PARAMETER Kind
        The valid kind ("linux" or "windows"), or "" when kind is missing or invalid.
        .PARAMETER Errors
        The list to add errors to.
        .EXAMPLE
        Test-OZOBuildJsonSource -Node $Source -Kind "windows" -Errors $Errors
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Kind,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    Set-StrictMode -Version Latest
    # Determine if source is an object
    If ($Node.Kind -cne "object") {
        # Wrong type; nothing inside is checked
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/source" -Message "source must be an object."
        Return
    }
    Test-OZOJsonObjectKey -Node $Node -Pointer "/source" -Defined "verify", "release", "mirror", "sha256", "file" -Errors $Errors
    $DownloadMethods = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    ForEach ($Method in @("debian-archive-release", "debian-cd-checksums", "almalinux-checksum")) {
        [Void]$DownloadMethods.Add($Method)
    }
    # Check verify first, on its own: "" (missing or invalid), "sha256" or a download method
    $Verify = ""
    # Determine if verify is present
    If ((Test-OZOJsonRequiredKey -Node $Node -Pointer "/source" -Key "verify" -Errors $Errors) -eq $true) {
        $VerifyNode = Get-OZOJsonMember -Node $Node -Key "verify"
        # Determine if verify is a string in the allowed set
        If ($VerifyNode.Kind -cne "string") {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/source/verify" -Message "verify must be a string."
        }
        ElseIf ([String]::Equals([String]$VerifyNode.Value, "sha256", [System.StringComparison]::Ordinal) -eq $true -or $DownloadMethods.Contains([String]$VerifyNode.Value) -eq $true) {
            $Verify = [String]$VerifyNode.Value
        }
        Else {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENUM" -Pointer "/source/verify" -Message "verify must be sha256, debian-archive-release, debian-cd-checksums or almalinux-checksum."
        }
    }
    # Decide which keys belong to the form verify selects
    $IsSha256 = [String]::Equals($Verify, "sha256", [System.StringComparison]::Ordinal)
    $IsDownload = $DownloadMethods.Contains($Verify)
    # Iterate over the form's keys in a fixed order; the errors are sorted later
    ForEach ($Key in @("release", "mirror", "sha256", "file")) {
        $Member = Get-OZOJsonMember -Node $Node -Key $Key
        $Pointer = "/source/" + $Key
        $BelongsToSha256 = ([String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Key, "file", [System.StringComparison]::Ordinal) -eq $true)
        # Determine if the key conflicts with a valid verify
        If ($null -ne $Member -and (($IsSha256 -eq $true -and $BelongsToSha256 -eq $false) -or ($IsDownload -eq $true -and $BelongsToSha256 -eq $true))) {
            # Conflict; the value isn't checked
            Add-OZOBuildJsonError -List $Errors -Code "BJ-CONFLICT" -Pointer $Pointer -Message ("source." + $Key + " doesn't belong with verify " + $Verify + ".")
            Continue
        }
        # Determine if the form requires this key (release for a download form, sha256 for the sha256 form)
        If (($IsDownload -eq $true -and [String]::Equals($Key, "release", [System.StringComparison]::Ordinal) -eq $true) -or ($IsSha256 -eq $true -and [String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true)) {
            # Required; report it if missing
            [Void](Test-OZOJsonRequiredKey -Node $Node -Pointer "/source" -Key $Key -Errors $Errors)
        }
        # Determine if the key is present; then check its value
        If ($null -eq $Member) {
            Continue
        }
        # Determine which value rule applies
        If ([String]::Equals($Key, "release", [System.StringComparison]::Ordinal) -eq $true) {
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern '[0-9]{1,3}(\.[0-9]{1,3}){0,2}' -MaxBytes 11 -Errors $Errors)
        }
        ElseIf ([String]::Equals($Key, "mirror", [System.StringComparison]::Ordinal) -eq $true) {
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern 'https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~%+-]+)*/?' -MaxBytes 256 -Errors $Errors)
        }
        ElseIf ([String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true) {
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern '[0-9a-f]{64}' -MaxBytes 64 -Errors $Errors)
        }
        Else {
            [Void](Test-OZOBuildPathValue -Node $Member -Pointer $Pointer -Errors $Errors)
        }
    }
    # Determine if a Windows source names a download method (an outer rule both tools report)
    If ([String]::Equals($Kind, "windows", [System.StringComparison]::Ordinal) -eq $true -and $IsDownload -eq $true) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-NOT-FOR-KIND" -Pointer "/source/verify" -Message "A Windows source is verified by sha256 only."
    }
}

Function Test-OZOBuildJsonDocument {
    <#
        .SYNOPSIS
        Runs phase 2 of build.json validation (structure) for the Windows tool.
        .DESCRIPTION
        Follows errors.md's gating rules: the root must be an object; schemaVersion first (missing, a case variant only, not an integer or not 1 is the only error); every key of every checked object is exact, BJ-KEY-CASE or BJ-UNKNOWN-KEY; kind decides the parts: kind linux is BJ-KIND-NOT-SUPPORTED and no part is checked, kind windows reports a linux part as BJ-WRONG-KIND-PART and a missing windows part as BJ-MISSING-KEY. The outer keys (name, volumeId, source) are always checked. The windows part is any object until its design is approved. Writes the errors to the pipeline, sorted; nothing when the document is valid.
        .PARAMETER Document
        The root node from ConvertFrom-OZOBuildJsonByte.
        .EXAMPLE
        Test-OZOBuildJsonDocument -Document $Parsed.Document
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Document
    )
    Set-StrictMode -Version Latest
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Rule 1: determine if the root is an object
    If ($Document.Kind -cne "object") {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "" -Message "The root must be an object."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Rule 2: schemaVersion first; determine if the exact key is present
    $SchemaVersion = Get-OZOJsonMember -Node $Document -Key "schemaVersion"
    If ($null -eq $SchemaVersion) {
        # Missing; a case variant is BJ-KEY-CASE at each variant, otherwise BJ-MISSING-KEY; either is the only error
        ForEach ($Key in $Document.Keys) {
            # Determine if this key is a case variant of schemaVersion
            If ([String]::Equals((ConvertTo-OZOAsciiLowerCase -Value $Key), "schemaversion", [System.StringComparison]::Ordinal) -eq $true) {
                Add-OZOBuildJsonError -List $Errors -Code "BJ-KEY-CASE" -Pointer ("/" + (ConvertTo-OZOJsonPointerToken -Key $Key)) -Message "This key differs from schemaVersion only in case; keys are case-sensitive."
            }
        }
        # Determine if no variant was found
        If ($Errors.Count -eq 0) {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-MISSING-KEY" -Pointer "/schemaVersion" -Message "The required key schemaVersion is missing."
        }
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Determine if schemaVersion is an integer (a JSON number written without fraction or exponent)
    If ($SchemaVersion.Kind -cne "number" -or (Test-OZOIntegerLexeme -Lexeme ([String]$SchemaVersion.Value)) -eq $false) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/schemaVersion" -Message "schemaVersion must be an integer."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Determine if schemaVersion is 1, compared by lexeme
    If ((Compare-OZOIntegerLexeme -Lexeme ([String]$SchemaVersion.Value) -Limit "1") -ne 0) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-SCHEMA-VERSION" -Pointer "/schemaVersion" -Message "This tool reads schemaVersion 1 only."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Rule 3: every root key is exact, a case variant or unknown
    Test-OZOJsonObjectKey -Node $Document -Pointer "" -Defined "schemaVersion", "kind", "name", "volumeId", "source", "linux", "windows" -Errors $Errors
    # Rule 5: kind; "" when missing or invalid
    $Kind = ""
    # Determine if kind is present exactly
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "kind" -Errors $Errors) -eq $true) {
        $KindNode = Get-OZOJsonMember -Node $Document -Key "kind"
        # Determine if kind is a string, and which
        If ($KindNode.Kind -cne "string") {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/kind" -Message "kind must be a string."
        }
        ElseIf ([String]::Equals([String]$KindNode.Value, "windows", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals([String]$KindNode.Value, "linux", [System.StringComparison]::Ordinal) -eq $true) {
            $Kind = [String]$KindNode.Value
        }
        Else {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENUM" -Pointer "/kind" -Message "kind must be windows or linux."
        }
    }
    # Determine which tool the kind belongs to
    If ([String]::Equals($Kind, "linux", [System.StringComparison]::Ordinal) -eq $true) {
        # The Linux tool's kind; no part is checked
        Add-OZOBuildJsonError -List $Errors -Code "BJ-KIND-NOT-SUPPORTED" -Pointer "/kind" -Message "This build is kind linux; use OZO-Customize-Linux-ISOs."
    }
    ElseIf ([String]::Equals($Kind, "windows", [System.StringComparison]::Ordinal) -eq $true) {
        # Determine if the Linux part is present
        If ($Document.Members.ContainsKey("linux") -eq $true) {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-WRONG-KIND-PART" -Pointer "/linux" -Message "A kind windows build has no linux part."
        }
        # Determine if the windows part is present, then check it
        If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "windows" -Errors $Errors) -eq $true) {
            $WindowsNode = Get-OZOJsonMember -Node $Document -Key "windows"
            # Determine if the windows part is an object; its keys are designed in step 4a (any object until then)
            If ($WindowsNode.Kind -cne "object") {
                Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/windows" -Message "windows must be an object."
            }
        }
    }
    # The outer keys are always checked; determine if name is present
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "name" -Errors $Errors) -eq $true) {
        [Void](Test-OZOJsonStringValue -Node (Get-OZOJsonMember -Node $Document -Key "name") -Pointer "/name" -Pattern '[a-z0-9][a-z0-9._-]{0,63}' -MaxBytes 64 -Errors $Errors)
    }
    $VolumeId = Get-OZOJsonMember -Node $Document -Key "volumeId"
    # Determine if volumeId is present (optional)
    If ($null -ne $VolumeId) {
        [Void](Test-OZOJsonStringValue -Node $VolumeId -Pointer "/volumeId" -Pattern '[A-Za-z0-9_.-]{1,32}' -MaxBytes 32 -Errors $Errors)
    }
    # Determine if source is present
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "source" -Errors $Errors) -eq $true) {
        Test-OZOBuildJsonSource -Node (Get-OZOJsonMember -Node $Document -Key "source") -Kind $Kind -Errors $Errors
    }
    Get-OZOSortedBuildJsonError -List $Errors
}

Function Test-OZOBuildJsonContent {
    <#
        .SYNOPSIS
        Validates build.json content (phases 1 and 2) for the Windows tool.
        .DESCRIPTION
        The content-only entry point errors.md requires: phase 1 (bytes and JSON) and, if it found nothing, phase 2 (structure). Writes the errors to the pipeline, sorted by pointer (UTF-8 bytes) and code; writes nothing when the content is valid.
        .PARAMETER Bytes
        The file's bytes.
        .EXAMPLE
        @(Test-OZOBuildJsonContent -Bytes ([System.IO.File]::ReadAllBytes("C:\Builds\Example\build.json"))).Count -eq 0
        Returns $true when the content is valid.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Byte[]]$Bytes
    )
    Set-StrictMode -Version Latest
    $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes $Bytes
    # Determine if phase 1 found errors
    If ($Parsed.Errors.Count -gt 0) {
        # Phase 1 errors; write them
        ForEach ($BuildJsonError in $Parsed.Errors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    Test-OZOBuildJsonDocument -Document $Parsed.Document
}

Function Get-OZOBuildFolderEntry {
    <#
        .SYNOPSIS
        Returns the entry of a folder whose name equals the given name exactly (ordinal), or $null.
        .DESCRIPTION
        Lists the folder instead of trusting Test-Path, which matches without regard to case on NTFS.
        .PARAMETER Folder
        The folder's full path.
        .PARAMETER Name
        The exact entry name.
        .EXAMPLE
        Get-OZOBuildFolderEntry -Folder "C:\Builds\Example" -Name "build.json"
        .OUTPUTS
        System.IO.FileSystemInfo
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileSystemInfo])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Folder,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Name
    )
    $Directory = New-Object -TypeName System.IO.DirectoryInfo -ArgumentList $Folder
    # Iterate over the folder's entries (hidden and system included)
    ForEach ($Entry in $Directory.GetFileSystemInfos()) {
        # Determine if the name matches exactly
        If ([String]::Equals($Entry.Name, $Name, [System.StringComparison]::Ordinal) -eq $true) {
            Return $Entry
        }
    }
    Return $null
}

Function Test-OZOBuildFolderFile {
    <#
        .SYNOPSIS
        Runs phase 3 of build.json validation (disk) on the build-folder paths of a valid document.
        .DESCRIPTION
        Walks each build-folder path one segment at a time from the build folder; the first failing check decides its code: BJ-FILE-NOT-FOUND (no entry with exactly that name, or a folder on the way is a file), BJ-FILE-LINK (the entry is a symbolic link, junction or other reparse point), BJ-FILE-NOT-REGULAR (the path names a folder), BJ-FILE-OUTSIDE (the full path isn't under the build folder; a second guard). Today the only build-folder path the Windows tool reads is source.file; the windows part's paths join when it is designed. Writes the errors to the pipeline, sorted.
        .PARAMETER LiteralPath
        The build folder.
        .PARAMETER Document
        The root node of a document that passed phase 2.
        .EXAMPLE
        Test-OZOBuildFolderFile -LiteralPath "C:\Builds\Example" -Document $Parsed.Document
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$LiteralPath,
        [Parameter(Mandatory = $true)][PSCustomObject]$Document
    )
    Set-StrictMode -Version Latest
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Root = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LiteralPath)).TrimEnd([Char]92, [Char]47)
    # Collect the build-folder paths: pointer and value
    $Paths = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Source = Get-OZOJsonMember -Node $Document -Key "source"
    # Determine if source.file is present
    If ($null -ne $Source -and $Source.Kind -ceq "object") {
        $File = Get-OZOJsonMember -Node $Source -Key "file"
        If ($null -ne $File -and $File.Kind -ceq "string") {
            $Paths.Add([PSCustomObject]@{ Pointer = "/source/file"; Value = [String]$File.Value })
        }
    }
    # Iterate over the paths
    ForEach ($BuildPath in $Paths) {
        $Segments = $BuildPath.Value.Split([Char]47)
        $Current = $Root
        $Code = $null
        # Iterate over the segments, from the build folder down
        For ($Index = 0; $Index -lt $Segments.Length; $Index++) {
            $Entry = Get-OZOBuildFolderEntry -Folder $Current -Name $Segments[$Index]
            $IsLast = ($Index -eq ($Segments.Length - 1))
            # Determine if the entry exists with exactly that name
            If ($null -eq $Entry) {
                $Code = "BJ-FILE-NOT-FOUND"
                Break
            }
            # Determine if the entry is a link or other reparse point
            If (($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                $Code = "BJ-FILE-LINK"
                Break
            }
            $IsFolder = (($Entry.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0)
            # Determine if a folder on the way is a file
            If ($IsLast -eq $false -and $IsFolder -eq $false) {
                $Code = "BJ-FILE-NOT-FOUND"
                Break
            }
            # Determine if the path names a folder
            If ($IsLast -eq $true -and $IsFolder -eq $true) {
                $Code = "BJ-FILE-NOT-REGULAR"
                Break
            }
            $Current = Join-Path -Path $Current -ChildPath $Entry.Name
        }
        # Determine if the walk passed; then the second guard: the full path is under the build folder
        If ($null -eq $Code -and [System.IO.Path]::GetFullPath($Current).StartsWith($Root + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::Ordinal) -eq $false) {
            $Code = "BJ-FILE-OUTSIDE"
        }
        # Determine if the path failed a check
        If ($null -ne $Code) {
            Add-OZOBuildJsonError -List $Errors -Code $Code -Pointer $BuildPath.Pointer -Message ("The file " + $BuildPath.Value + " in the build folder is missing (names are case-sensitive), not a regular file, a link or outside the folder.")
        }
    }
    Get-OZOSortedBuildJsonError -List $Errors
}

Function Test-OZOBuildFolder {
    <#
        .SYNOPSIS
        Validates a build folder (phases 0 to 3) for the Windows tool.
        .DESCRIPTION
        Phase 0: the folder must have an entry named exactly build.json (BJ-NO-BUILD-FILE), which is not a link (BJ-FILE-LINK at "") and is a regular file (BJ-FILE-NOT-REGULAR at ""). Then at most 65537 bytes are read and phases 1 and 2 run, then phase 3 (disk) if they found nothing. Each phase runs only if the earlier ones found nothing. Writes the errors to the pipeline, sorted; nothing when the folder is valid. The tool runs this on the operator's folder and again on the staged copy. Throws System.IO.DirectoryNotFoundException when the folder itself doesn't exist (an engine-level failure, not a build.json error).
        .PARAMETER LiteralPath
        The build folder.
        .EXAMPLE
        @(Test-OZOBuildFolder -LiteralPath "C:\Builds\Example").Count -eq 0
        Returns $true when the build folder is valid.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$LiteralPath
    )
    Set-StrictMode -Version Latest
    $Root = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LiteralPath))
    # Determine if the build folder exists
    If ([System.IO.Directory]::Exists($Root) -eq $false) {
        Throw (New-Object -TypeName System.IO.DirectoryNotFoundException -ArgumentList ("The build folder " + $Root + " doesn't exist."))
    }
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Phase 0: find build.json by listing the folder
    $Entry = Get-OZOBuildFolderEntry -Folder $Root -Name "build.json"
    If ($null -eq $Entry) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-NO-BUILD-FILE" -Pointer "" -Message "The build folder has no file named exactly build.json."
    }
    ElseIf (($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-FILE-LINK" -Pointer "" -Message "build.json is a link or other reparse point."
    }
    ElseIf (($Entry.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        Add-OZOBuildJsonError -List $Errors -Code "BJ-FILE-NOT-REGULAR" -Pointer "" -Message "build.json is a folder, not a file."
    }
    # Determine if phase 0 found errors
    If ($Errors.Count -gt 0) {
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Read at most 65537 bytes: enough to tell a too-large file
    $Stream = New-Object -TypeName System.IO.FileStream -ArgumentList $Entry.FullName, ([System.IO.FileMode]::Open), ([System.IO.FileAccess]::Read), ([System.IO.FileShare]::Read)
    Try {
        $Buffer = New-Object -TypeName Byte[] -ArgumentList 65537
        $Total = 0
        While ($Total -lt $Buffer.Length) {
            $Read = $Stream.Read($Buffer, $Total, $Buffer.Length - $Total)
            # Determine if the end of the file was reached
            If ($Read -le 0) {
                Break
            }
            $Total += $Read
        }
    }
    Finally {
        $Stream.Dispose()
    }
    $Bytes = New-Object -TypeName Byte[] -ArgumentList $Total
    [System.Array]::Copy($Buffer, $Bytes, $Total)
    # Phases 1 and 2
    $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes $Bytes
    # Determine if phase 1 found errors
    If ($Parsed.Errors.Count -gt 0) {
        ForEach ($BuildJsonError in $Parsed.Errors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    $StructureErrors = @(Test-OZOBuildJsonDocument -Document $Parsed.Document)
    # Determine if phase 2 found errors
    If ($StructureErrors.Count -gt 0) {
        ForEach ($BuildJsonError in $StructureErrors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    # Phase 3
    Test-OZOBuildFolderFile -LiteralPath $Root -Document $Parsed.Document
}
