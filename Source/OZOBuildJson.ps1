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

    Copyright (C) 2026 Andy Lievertz. Released under the GNU General Public
    License, version 3 only (GPL-3.0-only); see LICENSE.
#>

# FUNCTIONS
# ConvertTo-OZOAsciiLowerCase function
Function ConvertTo-OZOAsciiLowerCase {
    <#
        .SYNOPSIS
        Folds A-Z to a-z and leaves every other character alone.
        .DESCRIPTION
        The ConvertTo-OZOAsciiLowerCase function folds ASCII capital letters to lower case, for BJ-KEY-CASE and the reserved-name rules of build.json. It doesn't use String.ToLowerInvariant(), which also folds non-ASCII letters (U+0130 and, on PowerShell 7, U+212A KELVIN SIGN).
        .PARAMETER Value
        Specifies the string to fold.
        .EXAMPLE
        ConvertTo-OZOAsciiLowerCase -Value "SchemaVersion"
        Returns "schemaversion".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Value
    )
    Set-StrictMode -Version Latest
    # Split the value into characters to fold in place
    $Characters = $Value.ToCharArray()
    # Iterate over the characters, folding only A-Z
    For ($Index = 0; $Index -lt $Characters.Length; $Index++) {
        $Code = [Int]$Characters[$Index]
        # Determine if the character is an ASCII capital letter
        If ($Code -ge 65 -and $Code -le 90) {
            # Character is a capital letter; fold it
            $Characters[$Index] = [Char]($Code + 32)
        }
    }
    # Return the folded characters as a string
    Return (New-Object -TypeName String -ArgumentList (, $Characters))
}

# Test-OZOOrdinalEqual function
Function Test-OZOOrdinalEqual {
    <#
        .SYNOPSIS
        Compares two strings ordinally (code unit by code unit, nothing ignored or folded).
        .DESCRIPTION
        The Test-OZOOrdinalEqual function returns $true when two strings are equal code unit by code unit, and $false otherwise.
        .PARAMETER Left
        Specifies the first string.
        .PARAMETER Right
        Specifies the second string.
        .EXAMPLE
        Test-OZOOrdinalEqual -Left ("na" + [Char]0xAD + "me") -Right "name"
        Returns $false, where -ceq returns $true.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Left,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Right
    )
    # Return the ordinal comparison
    Return [String]::Equals($Left, $Right, [System.StringComparison]::Ordinal)
}

# Compare-OZOUtf8Ordinal function
Function Compare-OZOUtf8Ordinal {
    <#
        .SYNOPSIS
        Compares two strings by their UTF-8 bytes.
        .DESCRIPTION
        The Compare-OZOUtf8Ordinal function compares two strings by their UTF-8 bytes, one by one (a prefix sorts first), and returns a negative number, 0 or a positive number as Left sorts before, equal to or after Right. This is the order of build.json error pointers; UTF-16 ordinal order differs from it once a string holds characters above U+FFFF.
        .PARAMETER Left
        Specifies the first string.
        .PARAMETER Right
        Specifies the second string.
        .EXAMPLE
        Compare-OZOUtf8Ordinal -Left "/linux/extraFiles/10" -Right "/linux/extraFiles/2"
        Returns a negative number.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Left,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Right
    )
    Set-StrictMode -Version Latest
    # Encode both strings and find the length they share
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
    # Common part is equal; return the length difference, so the shorter sorts first
    Return ($LeftBytes.Length - $RightBytes.Length)
}

# Test-OZOIntegerLexeme function
Function Test-OZOIntegerLexeme {
    <#
        .SYNOPSIS
        Determines if a JSON number lexeme is an integer as build.json defines it.
        .DESCRIPTION
        The Test-OZOIntegerLexeme function returns $true when a lexeme matches -?(0|[1-9][0-9]*), the only form an integer field accepts; 1.0 and 1e0 are not integers (errors.md, "Numbers").
        .PARAMETER Lexeme
        Specifies the number exactly as written in the file.
        .EXAMPLE
        Test-OZOIntegerLexeme -Lexeme "1.0"
        Returns $false.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Lexeme
    )
    # Return true when the whole lexeme matches the integer form
    Return [Regex]::IsMatch($Lexeme, '\A-?(?:0|[1-9][0-9]*)\z')
}

# Compare-OZOIntegerLexeme function
Function Compare-OZOIntegerLexeme {
    <#
        .SYNOPSIS
        Compares an integer lexeme with a non-negative integer, by lexeme.
        .DESCRIPTION
        The Compare-OZOIntegerLexeme function compares without converting to [Int], [Long] or [Decimal], so a 5000-digit integer can't overflow (errors.md, "Numbers"); -0 is 0. It returns -1, 0 or 1 as the lexeme is below, equal to or above the limit.
        .PARAMETER Lexeme
        Specifies an integer lexeme, as accepted by Test-OZOIntegerLexeme.
        .PARAMETER Limit
        Specifies the value to compare with, written as digits with no sign and no leading zero.
        .EXAMPLE
        Compare-OZOIntegerLexeme -Lexeme "3600" -Limit "3599"
        Returns 1.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ Test-OZOIntegerLexeme -Lexeme $_ })][String]$Lexeme,
        [Parameter(Mandatory = $true)][ValidatePattern('\A(?:0|[1-9][0-9]*)\z', Options = 'None')][String]$Limit
    )
    Set-StrictMode -Version Latest
    # Determine if the lexeme is -0
    If ([String]::Equals($Lexeme, "-0", [System.StringComparison]::Ordinal) -eq $true) {
        # Lexeme is -0, which is the integer 0; compare it as 0
        $Lexeme = "0"
    }
    # Determine if the lexeme is negative
    If ($Lexeme.StartsWith("-", [System.StringComparison]::Ordinal) -eq $true) {
        # Lexeme is negative, so below any non-negative limit; return -1
        Return -1
    }
    # Determine if the lengths differ
    If ($Lexeme.Length -ne $Limit.Length) {
        # Lengths differ; with no leading zeros, the longer is larger
        Return [Math]::Sign($Lexeme.Length - $Limit.Length)
    }
    # Return the ordinal comparison; at the same length it is the numeric comparison of ASCII digits
    Return [Math]::Sign([String]::CompareOrdinal($Lexeme, $Limit))
}

# ConvertTo-OZOJsonPointerToken function
Function ConvertTo-OZOJsonPointerToken {
    <#
        .SYNOPSIS
        Escapes an object key for a JSON Pointer (RFC 6901): ~ becomes ~0 and / becomes ~1.
        .DESCRIPTION
        The ConvertTo-OZOJsonPointerToken function escapes ~ first and / second, as RFC 6901 requires, so the result is one reference token of a JSON Pointer.
        .PARAMETER Key
        Specifies the decoded key.
        .EXAMPLE
        ConvertTo-OZOJsonPointerToken -Key "a/b~c"
        Returns "a~1b~0c".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Key
    )
    # Return the escaped key; ~ goes first so the ~ of ~1 isn't escaped again
    Return $Key.Replace("~", "~0").Replace("/", "~1")
}

# Add-OZOBuildJsonError function
Function Add-OZOBuildJsonError {
    <#
        .SYNOPSIS
        Adds one build.json error (code, pointer, message) to a list.
        .DESCRIPTION
        The Add-OZOBuildJsonError function adds an OZO.BuildJsonError object with Code, Pointer and Message to the given list.
        .PARAMETER List
        Specifies the list to add to.
        .PARAMETER Code
        Specifies the error code from errors.md.
        .PARAMETER Pointer
        Specifies the JSON Pointer the error is reported at ("" is the whole file).
        .PARAMETER Message
        Specifies a message for people; its wording is not part of the contract.
        .EXAMPLE
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "" -Message "The root must be an object."
        Adds a BJ-TYPE error for the whole file to $Errors.
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$List,
        [Parameter(Mandatory = $true)][ValidatePattern('\ABJ-[A-Z0-9-]+\z', Options = 'None')][String]$Code,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Message
    )
    # Add the error object to the list
    $List.Add([PSCustomObject]@{
            PSTypeName = "OZO.BuildJsonError"
            Code       = $Code
            Pointer    = $Pointer
            Message    = $Message
        })
}

# Get-OZOSortedBuildJsonError function
Function Get-OZOSortedBuildJsonError {
    <#
        .SYNOPSIS
        Removes duplicate build.json errors and sorts them as errors.md requires.
        .DESCRIPTION
        The Get-OZOSortedBuildJsonError function keeps one error per (code, pointer) pair, the first seen, and sorts by the pointer's UTF-8 bytes, then by code compared as ASCII. It doesn't use Sort-Object, which compares strings with the current culture. It writes the errors to the pipeline.
        .PARAMETER List
        Specifies the errors to sort.
        .EXAMPLE
        Get-OZOSortedBuildJsonError -List $Errors
        Writes the errors without duplicates, in contract order.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$List
    )
    Set-StrictMode -Version Latest
    # Create an ordinal set of pairs seen and a list of the unique errors
    $Seen = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    $Unique = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Iterate over the errors, keeping the first of each (code, pointer) pair
    ForEach ($BuildJsonError in $List) {
        # Determine if this pair is new; NUL can't occur in a code, so it separates the two parts
        If ($Seen.Add($BuildJsonError.Code + [Char]0 + $BuildJsonError.Pointer) -eq $true) {
            # Pair is new; keep it
            $Unique.Add($BuildJsonError)
        }
    }
    # Iterate over the unique errors, sorting them with an insertion sort (stable; the lists are short)
    For ($Outer = 1; $Outer -lt $Unique.Count; $Outer++) {
        $Current = $Unique[$Outer]
        $Inner = $Outer - 1
        # Iterate backwards over the sorted part, shifting later items up
        While ($Inner -ge 0) {
            # Compare the pointers by their UTF-8 bytes
            $Order = Compare-OZOUtf8Ordinal -Left $Unique[$Inner].Pointer -Right $Current.Pointer
            # Determine if the pointers tie
            If ($Order -eq 0) {
                # Pointers tie; compare the codes, which are ASCII, so ordinal order is ASCII order
                $Order = [String]::CompareOrdinal($Unique[$Inner].Code, $Current.Code)
            }
            # Determine if the earlier item sorts before or with the current one
            If ($Order -le 0) {
                # Items are in order; stop shifting
                Break
            }
            # Shift the earlier item up one place
            $Unique[$Inner + 1] = $Unique[$Inner]
            $Inner--
        }
        # Place the current item in the gap
        $Unique[$Inner + 1] = $Current
    }
    # Iterate over the sorted errors, writing each to the pipeline
    ForEach ($BuildJsonError in $Unique) {
        Write-Output -InputObject $BuildJsonError
    }
}

# Measure-OZOJsonDepth function
Function Measure-OZOJsonDepth {
    <#
        .SYNOPSIS
        Measures the nesting depth of JSON text before it is parsed (BJ-TOO-DEEP).
        .DESCRIPTION
        The Measure-OZOJsonDepth function scans left to right as errors.md defines: outside strings, [ and { add 1 and ] and } subtract 1 (never below 0); a string starts at a double quote, a backslash inside it skips the next character, and it ends at the next double quote (an unterminated string runs to the end). It returns the highest count; the root object is depth 1. One regular-expression pass finds the characters that matter.
        .PARAMETER Text
        Specifies the decoded text, without its BOM.
        .EXAMPLE
        Measure-OZOJsonDepth -Text '{"a":[1]}'
        Returns 2.
        .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text
    )
    Set-StrictMode -Version Latest
    # Set the scan's starting state: depth 0, outside a string, nothing to skip
    $Depth = 0
    $Highest = 0
    $InString = $false
    $SkipAt = -1
    # Iterate over every backslash, double quote and bracket, in order
    ForEach ($Found in [Regex]::Matches($Text, '[\\"\[\]{}]')) {
        $Character = $Found.Value
        # Determine if this character was escaped by the backslash before it
        If ($Found.Index -eq $SkipAt) {
            # Character is escaped; skip it
            Continue
        }
        # Determine if the scan is inside a string
        If ($InString -eq $true) {
            # Scan is inside a string; determine if the character is a backslash
            If ([String]::Equals($Character, "\", [System.StringComparison]::Ordinal) -eq $true) {
                # Character is a backslash; skip the next character
                $SkipAt = $Found.Index + 1
            }
            # ElseIf determine if the character is a double quote
            ElseIf ([String]::Equals($Character, '"', [System.StringComparison]::Ordinal) -eq $true) {
                # Character is a double quote; the string ends
                $InString = $false
            }
            # Brackets inside a string don't count; go to the next character
            Continue
        }
        # Scan is outside a string; determine if the character is a double quote
        If ([String]::Equals($Character, '"', [System.StringComparison]::Ordinal) -eq $true) {
            # Character is a double quote; a string starts
            $InString = $true
        }
        # ElseIf determine if the character is an opening bracket
        ElseIf ([String]::Equals($Character, "[", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Character, "{", [System.StringComparison]::Ordinal) -eq $true) {
            # Character is an opening bracket; go one level deeper
            $Depth++
            # Determine if this is the deepest level so far
            If ($Depth -gt $Highest) {
                # Level is the deepest so far; remember it
                $Highest = $Depth
            }
        }
        # ElseIf determine if the character is a closing bracket
        ElseIf ([String]::Equals($Character, "]", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Character, "}", [System.StringComparison]::Ordinal) -eq $true) {
            # Character is a closing bracket; determine if the depth is above 0
            If ($Depth -gt 0) {
                # Depth is above 0; go one level up (never below 0)
                $Depth--
            }
        }
        # A backslash outside a string is just an invalid character; the parser refuses it
    }
    # Return the highest depth
    Return $Highest
}

# ConvertFrom-OZOJsonStringToken function
Function ConvertFrom-OZOJsonStringToken {
    <#
        .SYNOPSIS
        Decodes one JSON string token (quotes included) and refuses an unpaired surrogate.
        .DESCRIPTION
        The ConvertFrom-OZOJsonStringToken function decodes a token that has already matched the tokenizer's string pattern, so its escapes are well formed. It throws System.FormatException when the decoded value holds an unpaired surrogate, such as "\ud800" (BJ-SYNTAX).
        .PARAMETER Token
        Specifies the string token as written, with its quotes.
        .EXAMPLE
        ConvertFrom-OZOJsonStringToken -Token '"n\u0061me"'
        Returns "name".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Token
    )
    Set-StrictMode -Version Latest
    # Remove the quotes
    $Inner = $Token.Substring(1, $Token.Length - 2)
    # Determine if the token has any escape
    If ($Inner.IndexOf([Char]92) -ge 0) {
        # Token has escapes; replace each with the character it stands for
        $Evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
            # Parameters
            Param ($Escape)
            # Determine if this is a \u escape
            If ($Escape.Groups[1].Success -eq $true) {
                # Escape is \u; return its one UTF-16 code unit
                Return [String][Char][Convert]::ToInt32($Escape.Groups[1].Value, 16)
            }
            # Escape is a single character; return the character it stands for
            $Letter = $Escape.Groups[2].Value
            $Index = 'bfnrt"\/'.IndexOf($Letter, [System.StringComparison]::Ordinal)
            Return [String]([Char[]]@([Char]8, [Char]12, [Char]10, [Char]13, [Char]9, [Char]34, [Char]92, [Char]47))[$Index]
        }
        $Inner = [Regex]::Replace($Inner, '\\(?:u([0-9A-Fa-f]{4})|(["\\/bfnrt]))', $Evaluator)
    }
    # Determine if the value holds an unpaired surrogate; only an escape can create one, as the bytes were strict UTF-8
    If ([Regex]::IsMatch($Inner, '[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]') -eq $true) {
        # Value holds an unpaired surrogate; throw a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A \u escape leaves an unpaired surrogate.")
    }
    # Return the decoded value
    Return $Inner
}

# Read-OZOJsonValue function
Function Read-OZOJsonValue {
    <#
        .SYNOPSIS
        Reads one JSON value from the token list (the parser's recursive step).
        .DESCRIPTION
        The Read-OZOJsonValue function is internal to ConvertFrom-OZOBuildJsonByte. It advances State.Index past the value and returns a node: a PSCustomObject (PSTypeName OZO.JsonNode) with Kind (object, array, string, number, true, false or null), Value (the decoded string, or the number's lexeme), Keys (object keys in file order), Members (an Ordinal dictionary of key to node) and Items (array items). It records every duplicate key's pointer in State.Duplicates, and throws System.FormatException on a syntax error.
        .PARAMETER State
        Specifies the parser state: Types, Texts, Index, Count and Duplicates.
        .PARAMETER Pointer
        Specifies the JSON Pointer of the value being read.
        .EXAMPLE
        Read-OZOJsonValue -State $State -Pointer ""
        Reads the root value and returns its node.
        .OUTPUTS
        OZO.JsonNode
    #>
    # A simple function, not an advanced one: it runs once per value, and parameter binding was most of the cost of a 64 KB file
    [OutputType("OZO.JsonNode")]
    # Parameters
    Param (
        [PSCustomObject]$State,
        [String]$Pointer
    )
    # Determine if the tokens ran out where a value should start
    If ($State.Index -ge $State.Count) {
        # Tokens ran out; throw a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A value was expected at the end of the text.")
    }
    # Take the next token
    $Type = $State.Types[$State.Index]
    $Text = $State.Texts[$State.Index]
    $State.Index++
    # Create an empty node
    $Node = [PSCustomObject]@{
        PSTypeName = "OZO.JsonNode"
        Kind       = ""
        Value      = $null
        Keys       = $null
        Members    = $null
        Items      = $null
    }
    # Determine if the token starts an object (token types are the tokenizer's own ASCII names)
    If ($Type -ceq "{") {
        # Token starts an object; read its members
        $Node.Kind = "object"
        $Node.Keys = New-Object -TypeName "System.Collections.Generic.List[String]"
        $Node.Members = New-Object -TypeName "System.Collections.Generic.Dictionary[String,Object]" -ArgumentList ([System.StringComparer]::Ordinal)
        # Determine if the object is empty
        If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "}") {
            # Object is empty; return it
            $State.Index++
            Return $Node
        }
        # Iterate over the members until the closing brace
        While ($true) {
            # Determine if a key is missing where one should follow
            If ($State.Index -ge $State.Count -or $State.Types[$State.Index] -cne "string") {
                # Key is missing (a trailing comma, a bare word or the end of the text); throw a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "An object key was expected.")
            }
            # Decode the key
            $Key = ConvertFrom-OZOJsonStringToken -Token $State.Texts[$State.Index]
            $State.Index++
            # Determine if the colon after the key is missing
            If ($State.Index -ge $State.Count -or $State.Types[$State.Index] -cne ":") {
                # Colon is missing; throw a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A colon was expected after an object key.")
            }
            # Read the member's value at its own pointer
            $State.Index++
            $ChildPointer = $Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)
            $Child = Read-OZOJsonValue -State $State -Pointer $ChildPointer
            # Determine if the key was seen before in this object (ordinal, after decoding escapes)
            If ($Node.Members.ContainsKey($Key) -eq $true) {
                # Key is a duplicate; record it and keep the first value (the document is refused anyway)
                $State.Duplicates.Add($ChildPointer)
            }
            Else {
                # Key is new; keep it in file order
                $Node.Keys.Add($Key)
                $Node.Members.Add($Key, $Child)
            }
            # Determine if another member follows
            If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq ",") {
                # Another member follows; step past the comma
                $State.Index++
            }
            # ElseIf determine if the object ends
            ElseIf ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "}") {
                # Object ends; return it
                $State.Index++
                Return $Node
            }
            Else {
                # Neither follows; throw a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A comma or closing brace was expected.")
            }
        }
    }
    # ElseIf determine if the token starts an array
    ElseIf ($Type -ceq "[") {
        # Token starts an array; read its items
        $Node.Kind = "array"
        $Node.Items = New-Object -TypeName "System.Collections.Generic.List[Object]"
        # Determine if the array is empty
        If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "]") {
            # Array is empty; return it
            $State.Index++
            Return $Node
        }
        # Iterate over the items until the closing bracket
        While ($true) {
            # Read the item at its index pointer
            $Item = Read-OZOJsonValue -State $State -Pointer ($Pointer + "/" + $Node.Items.Count)
            $Node.Items.Add($Item)
            # Determine if another item follows
            If ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq ",") {
                # Another item follows; step past the comma
                $State.Index++
            }
            # ElseIf determine if the array ends
            ElseIf ($State.Index -lt $State.Count -and $State.Types[$State.Index] -ceq "]") {
                # Array ends; return it
                $State.Index++
                Return $Node
            }
            Else {
                # Neither follows (such as the 1 after 0 in [01]); throw a syntax error
                Throw (New-Object -TypeName System.FormatException -ArgumentList "A comma or closing bracket was expected.")
            }
        }
    }
    # ElseIf determine if the token is a string
    ElseIf ($Type -ceq "string") {
        # Token is a string; decode it
        $Node.Kind = "string"
        $Node.Value = ConvertFrom-OZOJsonStringToken -Token $Text
    }
    # ElseIf determine if the token is a number
    ElseIf ($Type -ceq "number") {
        # Token is a number; keep its lexeme
        $Node.Kind = "number"
        $Node.Value = $Text
    }
    # ElseIf determine if the token is a literal
    ElseIf ($Type -ceq "literal") {
        # Token is true, false or null; the token text is the kind
        $Node.Kind = $Text
    }
    Else {
        # No value starts here (a closing bracket, a colon, a comma or an invalid character); throw a syntax error
        Throw (New-Object -TypeName System.FormatException -ArgumentList "A value was expected.")
    }
    # Return the node
    Return $Node
}

# ConvertFrom-OZOBuildJsonByte function
Function ConvertFrom-OZOBuildJsonByte {
    <#
        .SYNOPSIS
        Runs phase 1 of build.json validation (bytes and JSON) and returns the parsed document.
        .DESCRIPTION
        The ConvertFrom-OZOBuildJsonByte function checks the following, in this order, and stops at the first that fails (pointer ""): BJ-TOO-LARGE (over 65536 bytes), BJ-ENCODING (not strict UTF-8 after removing one BOM), BJ-TOO-DEEP (nesting over 16), BJ-SYNTAX, BJ-TRAILING-DATA (anything but whitespace after the longest valid root value) and BJ-DUPLICATE-KEY (every duplicate, at its pointer). Numbers keep their lexemes and keys are kept exactly. It returns a PSCustomObject (PSTypeName OZO.BuildJsonParseResult) with Document (the root OZO.JsonNode, or $null when there are errors) and Errors (a list of OZO.BuildJsonError, sorted).
        .PARAMETER Bytes
        Specifies the file's bytes.
        .EXAMPLE
        $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes ([System.IO.File]::ReadAllBytes("C:\Builds\Example\build.json"))
        Parses the build.json file; $Parsed.Errors lists any phase 1 errors, and $Parsed.Document holds the document when there are none.
        .INPUTS
        None. You can't pipe objects to ConvertFrom-OZOBuildJsonByte.
        .OUTPUTS
        OZO.BuildJsonParseResult
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonParseResult")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Byte[]]$Bytes
    )
    Set-StrictMode -Version Latest
    # Create the error list and the result that carries it
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Result = [PSCustomObject]@{
        PSTypeName = "OZO.BuildJsonParseResult"
        Document   = $null
        Errors     = $Errors
    }
    # Determine if the file is too large (the BOM counts)
    If ($Bytes.Length -gt 65536) {
        # File is too large; report it and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TOO-LARGE" -Pointer "" -Message ("The file has more than 65536 bytes.")
        Return $Result
    }
    # Remove one leading UTF-8 BOM; a second one is not whitespace and fails as BJ-SYNTAX
    $Start = 0
    # Determine if the bytes start with a UTF-8 BOM
    If ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) {
        # Bytes start with a BOM; skip it
        $Start = 3
    }
    # Create a strict decoder, which throws on invalid bytes, overlong forms and encoded surrogates
    $Strict = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false, $true
    # Try to decode the bytes strictly
    Try {
        $Text = $Strict.GetString($Bytes, $Start, $Bytes.Length - $Start)
        # Success
    }
    Catch [System.Text.DecoderFallbackException] {
        # Failure; the bytes are not valid UTF-8, so report it and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-ENCODING" -Pointer "" -Message ("The file is not valid UTF-8: " + $_.Exception.Message)
        Return $Result
    }
    Catch {
        # Failure; a .NET method's exception arrives wrapped, so determine if the inner one is a decoding failure
        If ($_.Exception.GetBaseException() -is [System.Text.DecoderFallbackException]) {
            # Inner exception is a decoding failure; report it and stop
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENCODING" -Pointer "" -Message ("The file is not valid UTF-8: " + $_.Exception.GetBaseException().Message)
            Return $Result
        }
        # Inner exception is something else; rethrow it
        Throw
    }
    # Determine if the nesting is too deep (measured before parsing)
    If ((Measure-OZOJsonDepth -Text $Text) -gt 16) {
        # Nesting is too deep; report it and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TOO-DEEP" -Pointer "" -Message "The nesting depth is over 16."
        Return $Result
    }
    # Set the token pattern; whitespace is only space, tab, LF and CR
    $TokenPattern = '(?<ws>[ \t\n\r]+)|(?<string>"(?>[^"\\\x00-\x1F]+|\\["\\/bfnrt]|\\u[0-9A-Fa-f]{4})*")|(?<number>-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)|(?<literal>true|false|null)|(?<punct>[{}\[\]:,])|(?<bad>[\s\S])'
    $Types = New-Object -TypeName "System.Collections.Generic.List[String]"
    $Texts = New-Object -TypeName "System.Collections.Generic.List[String]"
    # Iterate over the tokens in one pass, keeping all but whitespace; Regex.Match with a start offset is quadratic on PowerShell 7.6
    ForEach ($Token in [Regex]::Matches($Text, $TokenPattern)) {
        # Determine if the token is whitespace
        If ($Token.Groups["ws"].Success -eq $true) {
            # Token is whitespace; drop it
            Continue
        }
        # ElseIf determine if the token is a string
        ElseIf ($Token.Groups["string"].Success -eq $true) {
            # Token is a string; record its type
            $Types.Add("string")
        }
        # ElseIf determine if the token is a number
        ElseIf ($Token.Groups["number"].Success -eq $true) {
            # Token is a number; record its type
            $Types.Add("number")
        }
        # ElseIf determine if the token is a literal
        ElseIf ($Token.Groups["literal"].Success -eq $true) {
            # Token is true, false or null; record its type
            $Types.Add("literal")
        }
        # ElseIf determine if the token is punctuation
        ElseIf ($Token.Groups["punct"].Success -eq $true) {
            # Token is punctuation, which is its own type
            $Types.Add($Token.Value)
        }
        Else {
            # Token is an invalid character; record it as bad for the parser to refuse
            $Types.Add("bad")
        }
        # Record the token's text
        $Texts.Add($Token.Value)
    }
    # Create the parser state
    $State = [PSCustomObject]@{
        Types      = $Types
        Texts      = $Texts
        Index      = 0
        Count      = $Types.Count
        Duplicates = (New-Object -TypeName "System.Collections.Generic.List[String]")
    }
    # Try to parse the root value
    Try {
        $Document = Read-OZOJsonValue -State $State -Pointer ""
        # Success
    }
    Catch {
        # Failure; determine if the parser refused the text (a FormatException, possibly wrapped)
        If ($_.Exception.GetBaseException() -is [System.FormatException]) {
            # Parser refused the text; report a syntax error and stop
            Add-OZOBuildJsonError -List $Errors -Code "BJ-SYNTAX" -Pointer "" -Message ("The file is not valid JSON: " + $_.Exception.GetBaseException().Message)
            Return $Result
        }
        # Exception is something else; rethrow it
        Throw
    }
    # Determine if anything but whitespace follows the root value
    If ($State.Index -lt $State.Count) {
        # Trailing data follows; report it and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TRAILING-DATA" -Pointer "" -Message "Something follows the JSON value."
        Return $Result
    }
    # Determine if any object had a duplicate key
    If ($State.Duplicates.Count -gt 0) {
        # Duplicate keys found; iterate over them, reporting each
        ForEach ($Duplicate in $State.Duplicates) {
            Add-OZOBuildJsonError -List $Errors -Code "BJ-DUPLICATE-KEY" -Pointer $Duplicate -Message "This key appears more than once in its object."
        }
        # Iterate over the sorted errors, collecting them into a new list; then stop
        $Sorted = New-Object -TypeName "System.Collections.Generic.List[Object]"
        ForEach ($BuildJsonError in @(Get-OZOSortedBuildJsonError -List $Errors)) {
            $Sorted.Add($BuildJsonError)
        }
        $Result.Errors = $Sorted
        Return $Result
    }
    # No errors; set the document and return the result
    $Result.Document = $Document
    Return $Result
}

# Get-OZOJsonMember function
Function Get-OZOJsonMember {
    <#
        .SYNOPSIS
        Returns an object node's member by its exact key (ordinal), or $null.
        .DESCRIPTION
        The Get-OZOJsonMember function looks the key up ordinally, so a key that differs only in case is not found.
        .PARAMETER Node
        Specifies an object node.
        .PARAMETER Key
        Specifies the exact key.
        .EXAMPLE
        Get-OZOJsonMember -Node $Document -Key "kind"
        Returns the node of the kind key, or $null when the document has no key named exactly kind.
        .OUTPUTS
        OZO.JsonNode
    #>
    [CmdletBinding()]
    [OutputType("OZO.JsonNode")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key
    )
    $Member = $null
    # Determine if the key is present exactly
    If ($Node.Members.TryGetValue($Key, [Ref]$Member) -eq $true) {
        # Key is present; return its member
        Return $Member
    }
    # Key is absent; return null
    Return $null
}

# Test-OZOJsonKeyVariant function
Function Test-OZOJsonKeyVariant {
    <#
        .SYNOPSIS
        Determines if an object has a key that equals a defined key under ASCII case folding but is not that key.
        .DESCRIPTION
        The Test-OZOJsonKeyVariant function returns $true when the object has a case variant of the key, and $false otherwise, including when it has only the key itself.
        .PARAMETER Node
        Specifies an object node.
        .PARAMETER Key
        Specifies the defined key.
        .EXAMPLE
        Test-OZOJsonKeyVariant -Node $Document -Key "name"
        Returns $true when the object has "Name" or "NAME".
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key
    )
    # Fold the defined key once
    $Folded = ConvertTo-OZOAsciiLowerCase -Value $Key
    # Iterate over the object's keys
    ForEach ($Present in $Node.Keys) {
        # Determine if this key is a case variant: equal after folding, different before
        If ([String]::Equals((ConvertTo-OZOAsciiLowerCase -Value $Present), $Folded, [System.StringComparison]::Ordinal) -eq $true -and [String]::Equals($Present, $Key, [System.StringComparison]::Ordinal) -eq $false) {
            # Key is a case variant; return true
            Return $true
        }
    }
    # No case variant found; return false
    Return $false
}

# Test-OZOJsonObjectKey function
Function Test-OZOJsonObjectKey {
    <#
        .SYNOPSIS
        Checks every key of an object against the keys defined at that place (gating rule 3).
        .DESCRIPTION
        The Test-OZOJsonObjectKey function finds each key exact, BJ-KEY-CASE (equal to a defined key under ASCII case folding only) or BJ-UNKNOWN-KEY, and reports the errors at the key's own pointer.
        .PARAMETER Node
        Specifies an object node.
        .PARAMETER Pointer
        Specifies the object's pointer.
        .PARAMETER Defined
        Specifies the keys defined at that place.
        .PARAMETER Errors
        Specifies the list to add errors to.
        .EXAMPLE
        Test-OZOJsonObjectKey -Node $Source -Pointer "/source" -Defined "verify", "release" -Errors $Errors
        Adds an error to $Errors for each key of source other than verify and release.
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][String[]]$Defined,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Create ordinal sets of the defined keys, exact and folded
    $Exact = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    $Folded = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    # Iterate over the defined keys, adding each to both sets
    ForEach ($Key in $Defined) {
        [Void]$Exact.Add($Key)
        [Void]$Folded.Add((ConvertTo-OZOAsciiLowerCase -Value $Key))
    }
    # Iterate over the object's keys in file order
    ForEach ($Key in $Node.Keys) {
        $KeyPointer = $Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)
        # Determine if the key is defined exactly
        If ($Exact.Contains($Key) -eq $true) {
            # Key is defined; go to the next key
            Continue
        }
        # ElseIf determine if the key is a case variant of a defined key
        ElseIf ($Folded.Contains((ConvertTo-OZOAsciiLowerCase -Value $Key)) -eq $true) {
            # Key is a case variant; report BJ-KEY-CASE
            Add-OZOBuildJsonError -List $Errors -Code "BJ-KEY-CASE" -Pointer $KeyPointer -Message "This key differs from a defined key only in case; keys are case-sensitive."
        }
        Else {
            # Key is unknown; report BJ-UNKNOWN-KEY
            Add-OZOBuildJsonError -List $Errors -Code "BJ-UNKNOWN-KEY" -Pointer $KeyPointer -Message "This key is not defined here."
        }
    }
}

# Test-OZOJsonRequiredKey function
Function Test-OZOJsonRequiredKey {
    <#
        .SYNOPSIS
        Reports BJ-MISSING-KEY when a required key is absent and no case variant of it is present.
        .DESCRIPTION
        The Test-OZOJsonRequiredKey function returns $true when the key is present exactly, and $false otherwise. A case variant is already BJ-KEY-CASE, so the key is reported missing only when no variant is present.
        .PARAMETER Node
        Specifies an object node.
        .PARAMETER Pointer
        Specifies the object's pointer.
        .PARAMETER Key
        Specifies the required key.
        .PARAMETER Errors
        Specifies the list to add errors to.
        .EXAMPLE
        Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "name" -Errors $Errors
        Returns $true when the key is present exactly.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Key,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the key is present exactly
    If ($Node.Members.ContainsKey($Key) -eq $true) {
        # Key is present; return true
        Return $true
    }
    # Determine if no case variant stands in for it (a variant is already BJ-KEY-CASE, not also missing)
    If ((Test-OZOJsonKeyVariant -Node $Node -Key $Key) -eq $false) {
        # Key is truly missing; report BJ-MISSING-KEY
        Add-OZOBuildJsonError -List $Errors -Code "BJ-MISSING-KEY" -Pointer ($Pointer + "/" + (ConvertTo-OZOJsonPointerToken -Key $Key)) -Message ("The required key " + $Key + " is missing.")
    }
    # Key isn't present exactly; return false
    Return $false
}

# Test-OZOJsonStringValue function
Function Test-OZOJsonStringValue {
    <#
        .SYNOPSIS
        Checks a string value's type, UTF-8 byte length and full-match pattern (BJ-TYPE, BJ-PATTERN).
        .DESCRIPTION
        The Test-OZOJsonStringValue function checks the length limit, in UTF-8 bytes, before the pattern. The pattern is a bare body matched as '\A(?:body)\z', case-sensitive, so $ can't match before a final newline. It returns $true when the value is valid.
        .PARAMETER Node
        Specifies the value's node.
        .PARAMETER Pointer
        Specifies the value's pointer.
        .PARAMETER Pattern
        Specifies the bare pattern body (ASCII classes only).
        .PARAMETER MaxBytes
        Specifies the length limit in UTF-8 bytes.
        .PARAMETER Errors
        Specifies the list to add errors to.
        .EXAMPLE
        Test-OZOJsonStringValue -Node $Name -Pointer "/name" -Pattern '[a-z0-9][a-z0-9._-]{0,63}' -MaxBytes 64 -Errors $Errors
        Returns $true when the value is valid.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Pattern,
        [Parameter(Mandatory = $true)][ValidateRange(1, 65536)][Int32]$MaxBytes,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the value is not a string
    If ($Node.Kind -cne "string") {
        # Value is not a string (null included); report BJ-TYPE
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer $Pointer -Message "This value must be a string."
        Return $false
    }
    # Determine if the value is over its length limit or doesn't match its pattern
    If ([System.Text.Encoding]::UTF8.GetByteCount([String]$Node.Value) -gt $MaxBytes -or [Regex]::IsMatch([String]$Node.Value, '\A(?:' + $Pattern + ')\z') -eq $false) {
        # Value is too long or doesn't match; report BJ-PATTERN
        Add-OZOBuildJsonError -List $Errors -Code "BJ-PATTERN" -Pointer $Pointer -Message ("This value is longer than " + $MaxBytes + " bytes or doesn't match its pattern.")
        Return $false
    }
    # Value is valid; return true
    Return $true
}

# Get-OZOBuildPathError function
Function Get-OZOBuildPathError {
    <#
        .SYNOPSIS
        Decides the one lexical error code of a build-folder path, or $null if it has none.
        .DESCRIPTION
        The Get-OZOBuildPathError function checks in the order errors.md gives and returns the first code that applies: empty or over 255 UTF-8 bytes (BJ-PATH-CHARS); BJ-PATH-ABSOLUTE (starts with / or \, or a drive letter and colon); BJ-PATH-TRAVERSAL (a .. segment, splitting on / and \); BJ-PATH-DEVICE (a segment whose part before its first dot, ASCII case-folded, is a DOS device name); then the rest of BJ-PATH-CHARS (\, :, an empty, . or over-64-byte segment, or a segment not matching the segment pattern).
        .PARAMETER Path
        Specifies the path as written in build.json.
        .EXAMPLE
        Get-OZOBuildPathError -Path "x\con"
        Returns "BJ-PATH-DEVICE".
        .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([String])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path
    )
    Set-StrictMode -Version Latest
    # Measure the path in UTF-8 bytes
    $Length = [System.Text.Encoding]::UTF8.GetByteCount($Path)
    # Determine if the path is empty or too long
    If ($Length -eq 0 -or $Length -gt 255) {
        # Path is empty or too long; return BJ-PATH-CHARS
        Return "BJ-PATH-CHARS"
    }
    # Determine if the path is absolute: a leading slash or backslash (UNC included), or an ASCII drive letter and colon
    If ([Regex]::IsMatch($Path, '\A(?:[/\\]|[A-Za-z]:)') -eq $true) {
        # Path is absolute; return BJ-PATH-ABSOLUTE
        Return "BJ-PATH-ABSOLUTE"
    }
    # Split the path into segments on both slashes
    $Segments = [Regex]::Split($Path, '[/\\]')
    # Iterate over the segments, looking for ..
    ForEach ($Segment in $Segments) {
        # Determine if the segment is ..
        If ([String]::Equals($Segment, "..", [System.StringComparison]::Ordinal) -eq $true) {
            # Segment is ..; return BJ-PATH-TRAVERSAL
            Return "BJ-PATH-TRAVERSAL"
        }
    }
    # Create an ordinal set of the DOS device names, in lower case
    $Devices = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    # Iterate over the device names without a digit, adding each
    ForEach ($Device in @("con", "prn", "aux", "nul")) {
        [Void]$Devices.Add($Device)
    }
    # Iterate over the digits 0 to 9, adding com and lpt with each
    For ($Digit = 0; $Digit -le 9; $Digit++) {
        [Void]$Devices.Add("com" + $Digit)
        [Void]$Devices.Add("lpt" + $Digit)
    }
    # Iterate over the segments, looking for device names
    ForEach ($Segment in $Segments) {
        $Dot = $Segment.IndexOf(".", [System.StringComparison]::Ordinal)
        $Stem = $Segment
        # Determine if the segment has a dot
        If ($Dot -ge 0) {
            # Segment has a dot; the device name is the part before the first one
            $Stem = $Segment.Substring(0, $Dot)
        }
        # Determine if the stem, ASCII case-folded, is a device name
        If ($Devices.Contains((ConvertTo-OZOAsciiLowerCase -Value $Stem)) -eq $true) {
            # Stem is a device name; return BJ-PATH-DEVICE
            Return "BJ-PATH-DEVICE"
        }
    }
    # Determine if the path holds a backslash or a colon
    If ($Path.IndexOf([Char]92) -ge 0 -or $Path.IndexOf([Char]58) -ge 0) {
        # Path holds a backslash or a colon; return BJ-PATH-CHARS
        Return "BJ-PATH-CHARS"
    }
    # Iterate over the segments, checking each one's form
    ForEach ($Segment in $Segments) {
        # Determine if the segment is empty, ., over 64 bytes or not matching the segment pattern
        If ($Segment.Length -eq 0 -or [String]::Equals($Segment, ".", [System.StringComparison]::Ordinal) -eq $true -or [System.Text.Encoding]::UTF8.GetByteCount($Segment) -gt 64 -or [Regex]::IsMatch($Segment, '\A(?:[A-Za-z0-9_](?:[A-Za-z0-9._ -]{0,62}[A-Za-z0-9_-])?)\z') -eq $false) {
            # Segment's form is not allowed; return BJ-PATH-CHARS
            Return "BJ-PATH-CHARS"
        }
    }
    # Path has no lexical error; return null
    Return $null
}

# Test-OZOBuildPathValue function
Function Test-OZOBuildPathValue {
    <#
        .SYNOPSIS
        Checks a build-folder path value (BJ-TYPE, then its one path code).
        .DESCRIPTION
        The Test-OZOBuildPathValue function reports BJ-TYPE when the value isn't a string, or the code from Get-OZOBuildPathError when the path has one. It returns $true when the path is valid.
        .PARAMETER Node
        Specifies the value's node.
        .PARAMETER Pointer
        Specifies the value's pointer.
        .PARAMETER Errors
        Specifies the list to add errors to.
        .EXAMPLE
        Test-OZOBuildPathValue -Node $File -Pointer "/source/file" -Errors $Errors
        Returns $true when the path is valid.
        .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Pointer,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    # Determine if the value is not a string
    If ($Node.Kind -cne "string") {
        # Value is not a string; report BJ-TYPE
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer $Pointer -Message "This path must be a string."
        Return $false
    }
    # Get the path's lexical error code, if any
    $Code = Get-OZOBuildPathError -Path ([String]$Node.Value)
    # Determine if the path has an error
    If ($null -ne $Code) {
        # Path has an error; report its code
        Add-OZOBuildJsonError -List $Errors -Code $Code -Pointer $Pointer -Message "This build-folder path is not allowed: it must be relative, inside the build folder, with forward slashes and plain ASCII names."
        Return $false
    }
    # Path is valid; return true
    Return $true
}

# Test-OZOBuildJsonSource function
Function Test-OZOBuildJsonSource {
    <#
        .SYNOPSIS
        Checks build.json's source object (gating rule 6, and BJ-NOT-FOR-KIND).
        .DESCRIPTION
        The Test-OZOBuildJsonSource function checks verify first, on its own. With a valid verify, keys of the other form are BJ-CONFLICT (their values aren't checked) and the form's required key may be missing; with verify missing or invalid, each present key's value is checked on its own. Then, when kind is valid and is windows, a download verify is BJ-NOT-FOR-KIND. The image-dependent source rules (gating rule 7) need linux.image, so the Windows tool never reports them.
        .PARAMETER Node
        Specifies the source node.
        .PARAMETER Kind
        Specifies the valid kind ("linux" or "windows"), or "" when kind is missing or invalid.
        .PARAMETER Errors
        Specifies the list to add errors to.
        .EXAMPLE
        Test-OZOBuildJsonSource -Node $Source -Kind "windows" -Errors $Errors
        Adds the errors of a Windows build's source object to $Errors.
        .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Node,
        [Parameter(Mandatory = $true)][AllowEmptyString()][String]$Kind,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[Object]]$Errors
    )
    Set-StrictMode -Version Latest
    # Determine if source is not an object
    If ($Node.Kind -cne "object") {
        # Value of source is not an object; report BJ-TYPE and check nothing inside
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/source" -Message "source must be an object."
        Return
    }
    # Check source's keys against the defined ones
    Test-OZOJsonObjectKey -Node $Node -Pointer "/source" -Defined "verify", "release", "mirror", "sha256", "file" -Errors $Errors
    # Create an ordinal set of the download methods
    $DownloadMethods = New-Object -TypeName "System.Collections.Generic.HashSet[String]" -ArgumentList ([System.StringComparer]::Ordinal)
    # Iterate over the download methods, adding each
    ForEach ($Method in @("debian-archive-release", "debian-cd-checksums", "almalinux-checksum")) {
        [Void]$DownloadMethods.Add($Method)
    }
    # Check verify first, on its own: "" (missing or invalid), "sha256" or a download method
    $Verify = ""
    # Determine if verify is present
    If ((Test-OZOJsonRequiredKey -Node $Node -Pointer "/source" -Key "verify" -Errors $Errors) -eq $true) {
        # Key verify is present; get its node
        $VerifyNode = Get-OZOJsonMember -Node $Node -Key "verify"
        # Determine if verify is not a string
        If ($VerifyNode.Kind -cne "string") {
            # Value of verify is not a string; report BJ-TYPE
            Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/source/verify" -Message "verify must be a string."
        }
        # ElseIf determine if verify is sha256 or a download method
        ElseIf ([String]::Equals([String]$VerifyNode.Value, "sha256", [System.StringComparison]::Ordinal) -eq $true -or $DownloadMethods.Contains([String]$VerifyNode.Value) -eq $true) {
            # Value of verify is allowed; keep it
            $Verify = [String]$VerifyNode.Value
        }
        Else {
            # Value of verify is not in the allowed set; report BJ-ENUM
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENUM" -Pointer "/source/verify" -Message "verify must be sha256, debian-archive-release, debian-cd-checksums or almalinux-checksum."
        }
    }
    # Decide which form verify selects; both are false when verify is missing or invalid
    $IsSha256 = [String]::Equals($Verify, "sha256", [System.StringComparison]::Ordinal)
    $IsDownload = $DownloadMethods.Contains($Verify)
    # Iterate over the form's keys in a fixed order; the errors are sorted later
    ForEach ($Key in @("release", "mirror", "sha256", "file")) {
        # Get the key's member and pointer, and whether the key belongs to the sha256 form
        $Member = Get-OZOJsonMember -Node $Node -Key $Key
        $Pointer = "/source/" + $Key
        $BelongsToSha256 = ([String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals($Key, "file", [System.StringComparison]::Ordinal) -eq $true)
        # Determine if the key conflicts with a valid verify
        If ($null -ne $Member -and (($IsSha256 -eq $true -and $BelongsToSha256 -eq $false) -or ($IsDownload -eq $true -and $BelongsToSha256 -eq $true))) {
            # Key conflicts; report BJ-CONFLICT and leave its value unchecked
            Add-OZOBuildJsonError -List $Errors -Code "BJ-CONFLICT" -Pointer $Pointer -Message ("source." + $Key + " doesn't belong with verify " + $Verify + ".")
            Continue
        }
        # Determine if the form requires this key (release for a download form, sha256 for the sha256 form)
        If (($IsDownload -eq $true -and [String]::Equals($Key, "release", [System.StringComparison]::Ordinal) -eq $true) -or ($IsSha256 -eq $true -and [String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true)) {
            # Key is required; report it if missing
            [Void](Test-OZOJsonRequiredKey -Node $Node -Pointer "/source" -Key $Key -Errors $Errors)
        }
        # Determine if the key is absent
        If ($null -eq $Member) {
            # Key is absent; there is no value to check
            Continue
        }
        # Determine if the key is release
        If ([String]::Equals($Key, "release", [System.StringComparison]::Ordinal) -eq $true) {
            # Key is release; check it as a release number
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern '[0-9]{1,3}(\.[0-9]{1,3}){0,2}' -MaxBytes 11 -Errors $Errors)
        }
        # ElseIf determine if the key is mirror
        ElseIf ([String]::Equals($Key, "mirror", [System.StringComparison]::Ordinal) -eq $true) {
            # Key is mirror; check it as an HTTPS URL
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern 'https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~%+-]+)*/?' -MaxBytes 256 -Errors $Errors)
        }
        # ElseIf determine if the key is sha256
        ElseIf ([String]::Equals($Key, "sha256", [System.StringComparison]::Ordinal) -eq $true) {
            # Key is sha256; check it as 64 lower-case hex digits
            [Void](Test-OZOJsonStringValue -Node $Member -Pointer $Pointer -Pattern '[0-9a-f]{64}' -MaxBytes 64 -Errors $Errors)
        }
        Else {
            # Key is file; check it as a build-folder path
            [Void](Test-OZOBuildPathValue -Node $Member -Pointer $Pointer -Errors $Errors)
        }
    }
    # Determine if a Windows source names a download method (an outer rule both tools report)
    If ([String]::Equals($Kind, "windows", [System.StringComparison]::Ordinal) -eq $true -and $IsDownload -eq $true) {
        # Windows source names a download method; report BJ-NOT-FOR-KIND
        Add-OZOBuildJsonError -List $Errors -Code "BJ-NOT-FOR-KIND" -Pointer "/source/verify" -Message "A Windows source is verified by sha256 only."
    }
}

# Test-OZOBuildJsonDocument function
Function Test-OZOBuildJsonDocument {
    <#
        .SYNOPSIS
        Runs phase 2 of build.json validation (structure) for the Windows tool.
        .DESCRIPTION
        The Test-OZOBuildJsonDocument function follows errors.md's gating rules: the root must be an object; schemaVersion comes first (missing, a case variant only, not an integer or not 1 is the only error); every key of every checked object is exact, BJ-KEY-CASE or BJ-UNKNOWN-KEY; and kind decides the parts: kind linux is BJ-KIND-NOT-SUPPORTED and no part is checked, while kind windows reports a linux part as BJ-WRONG-KIND-PART and a missing windows part as BJ-MISSING-KEY. The outer keys (name, volumeId, source) are always checked. The windows part is any object until its design is approved. It writes the errors to the pipeline, sorted, and nothing when the document is valid.
        .PARAMETER Document
        Specifies the root node from ConvertFrom-OZOBuildJsonByte.
        .EXAMPLE
        Test-OZOBuildJsonDocument -Document $Parsed.Document
        Writes the structure errors of a parsed document, or nothing when it is valid.
        .INPUTS
        None. You can't pipe objects to Test-OZOBuildJsonDocument.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject]$Document
    )
    Set-StrictMode -Version Latest
    # Create the error list
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Determine if the root is not an object (rule 1)
    If ($Document.Kind -cne "object") {
        # Root is not an object; write BJ-TYPE and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "" -Message "The root must be an object."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Get schemaVersion, which is checked first (rule 2)
    $SchemaVersion = Get-OZOJsonMember -Node $Document -Key "schemaVersion"
    # Determine if schemaVersion is missing as an exact key
    If ($null -eq $SchemaVersion) {
        # Key schemaVersion is missing; iterate over the keys, since each case variant is BJ-KEY-CASE, otherwise it is BJ-MISSING-KEY, and either is the only error
        ForEach ($Key in $Document.Keys) {
            # Determine if this key is a case variant of schemaVersion
            If ([String]::Equals((ConvertTo-OZOAsciiLowerCase -Value $Key), "schemaversion", [System.StringComparison]::Ordinal) -eq $true) {
                # Key is a case variant; report BJ-KEY-CASE
                Add-OZOBuildJsonError -List $Errors -Code "BJ-KEY-CASE" -Pointer ("/" + (ConvertTo-OZOJsonPointerToken -Key $Key)) -Message "This key differs from schemaVersion only in case; keys are case-sensitive."
            }
        }
        # Determine if no variant was found
        If ($Errors.Count -eq 0) {
            # No variant was found; report BJ-MISSING-KEY
            Add-OZOBuildJsonError -List $Errors -Code "BJ-MISSING-KEY" -Pointer "/schemaVersion" -Message "The required key schemaVersion is missing."
        }
        # Write the error and stop
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Determine if schemaVersion is not an integer (a JSON number written without fraction or exponent)
    If ($SchemaVersion.Kind -cne "number" -or (Test-OZOIntegerLexeme -Lexeme ([String]$SchemaVersion.Value)) -eq $false) {
        # Value of schemaVersion is not an integer; write BJ-TYPE and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/schemaVersion" -Message "schemaVersion must be an integer."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Determine if schemaVersion is not 1, compared by lexeme
    If ((Compare-OZOIntegerLexeme -Lexeme ([String]$SchemaVersion.Value) -Limit "1") -ne 0) {
        # Value of schemaVersion is not 1; write BJ-SCHEMA-VERSION and stop
        Add-OZOBuildJsonError -List $Errors -Code "BJ-SCHEMA-VERSION" -Pointer "/schemaVersion" -Message "This tool reads schemaVersion 1 only."
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Check that every root key is exact, a case variant or unknown (rule 3)
    Test-OZOJsonObjectKey -Node $Document -Pointer "" -Defined "schemaVersion", "kind", "name", "volumeId", "source", "linux", "windows" -Errors $Errors
    # Set kind to "" until it is found valid (rule 5)
    $Kind = ""
    # Determine if kind is present exactly
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "kind" -Errors $Errors) -eq $true) {
        # Key kind is present; get its node
        $KindNode = Get-OZOJsonMember -Node $Document -Key "kind"
        # Determine if kind is not a string
        If ($KindNode.Kind -cne "string") {
            # Value of kind is not a string; report BJ-TYPE
            Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/kind" -Message "kind must be a string."
        }
        # ElseIf determine if kind is windows or linux
        ElseIf ([String]::Equals([String]$KindNode.Value, "windows", [System.StringComparison]::Ordinal) -eq $true -or [String]::Equals([String]$KindNode.Value, "linux", [System.StringComparison]::Ordinal) -eq $true) {
            # Value of kind is windows or linux; keep it
            $Kind = [String]$KindNode.Value
        }
        Else {
            # Value of kind is another string; report BJ-ENUM
            Add-OZOBuildJsonError -List $Errors -Code "BJ-ENUM" -Pointer "/kind" -Message "kind must be windows or linux."
        }
    }
    # Determine if kind is linux
    If ([String]::Equals($Kind, "linux", [System.StringComparison]::Ordinal) -eq $true) {
        # Kind is linux, the Linux tool's kind; report BJ-KIND-NOT-SUPPORTED and check no part
        Add-OZOBuildJsonError -List $Errors -Code "BJ-KIND-NOT-SUPPORTED" -Pointer "/kind" -Message "This build is kind linux; use OZO-Customize-Linux-ISOs."
    }
    # ElseIf determine if kind is windows
    ElseIf ([String]::Equals($Kind, "windows", [System.StringComparison]::Ordinal) -eq $true) {
        # Kind is windows; determine if the linux part is present
        If ($Document.Members.ContainsKey("linux") -eq $true) {
            # Linux part is present; report BJ-WRONG-KIND-PART
            Add-OZOBuildJsonError -List $Errors -Code "BJ-WRONG-KIND-PART" -Pointer "/linux" -Message "A kind windows build has no linux part."
        }
        # Determine if the windows part is present
        If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "windows" -Errors $Errors) -eq $true) {
            # Windows part is present; get its node
            $WindowsNode = Get-OZOJsonMember -Node $Document -Key "windows"
            # Determine if the windows part is not an object; any object passes until its keys are designed (step 4a proposal)
            If ($WindowsNode.Kind -cne "object") {
                # Windows part is not an object; report BJ-TYPE
                Add-OZOBuildJsonError -List $Errors -Code "BJ-TYPE" -Pointer "/windows" -Message "windows must be an object."
            }
        }
    }
    # Determine if name is present; the outer keys are always checked
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "name" -Errors $Errors) -eq $true) {
        # Key name is present; check its value
        [Void](Test-OZOJsonStringValue -Node (Get-OZOJsonMember -Node $Document -Key "name") -Pointer "/name" -Pattern '[a-z0-9][a-z0-9._-]{0,63}' -MaxBytes 64 -Errors $Errors)
    }
    # Get volumeId, which is optional
    $VolumeId = Get-OZOJsonMember -Node $Document -Key "volumeId"
    # Determine if volumeId is present
    If ($null -ne $VolumeId) {
        # Key volumeId is present; check its value
        [Void](Test-OZOJsonStringValue -Node $VolumeId -Pointer "/volumeId" -Pattern '[A-Za-z0-9_.-]{1,32}' -MaxBytes 32 -Errors $Errors)
    }
    # Determine if source is present
    If ((Test-OZOJsonRequiredKey -Node $Document -Pointer "" -Key "source" -Errors $Errors) -eq $true) {
        # Key source is present; check the source object
        Test-OZOBuildJsonSource -Node (Get-OZOJsonMember -Node $Document -Key "source") -Kind $Kind -Errors $Errors
    }
    # Write the errors, sorted
    Get-OZOSortedBuildJsonError -List $Errors
}

# Test-OZOBuildJsonContent function
Function Test-OZOBuildJsonContent {
    <#
        .SYNOPSIS
        Validates build.json content (phases 1 and 2) for the Windows tool.
        .DESCRIPTION
        The Test-OZOBuildJsonContent function is the content-only entry point errors.md requires. It runs phase 1 (bytes and JSON) and, if that found nothing, phase 2 (structure). It writes the errors to the pipeline, sorted by pointer (UTF-8 bytes) and code, and writes nothing when the content is valid.
        .PARAMETER Bytes
        Specifies the file's bytes.
        .EXAMPLE
        @(Test-OZOBuildJsonContent -Bytes ([System.IO.File]::ReadAllBytes("C:\Builds\Example\build.json"))).Count -eq 0
        Returns $true when the content is valid.
        .INPUTS
        None. You can't pipe objects to Test-OZOBuildJsonContent.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Byte[]]$Bytes
    )
    Set-StrictMode -Version Latest
    # Run phase 1
    $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes $Bytes
    # Determine if phase 1 found errors
    If ($Parsed.Errors.Count -gt 0) {
        # Phase 1 found errors; iterate over them, writing each, and stop
        ForEach ($BuildJsonError in $Parsed.Errors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    # Run phase 2, which writes its own errors
    Test-OZOBuildJsonDocument -Document $Parsed.Document
}

# Get-OZOBuildFolderEntry function
Function Get-OZOBuildFolderEntry {
    <#
        .SYNOPSIS
        Returns the entry of a folder whose name equals the given name exactly (ordinal), or $null.
        .DESCRIPTION
        The Get-OZOBuildFolderEntry function lists the folder instead of trusting Test-Path, which matches without regard to case on NTFS.
        .PARAMETER Folder
        Specifies the folder's full path.
        .PARAMETER Name
        Specifies the exact entry name.
        .EXAMPLE
        Get-OZOBuildFolderEntry -Folder "C:\Builds\Example" -Name "build.json"
        Returns the entry named exactly build.json, or $null when there is none (Build.json doesn't count).
        .OUTPUTS
        System.IO.FileSystemInfo
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileSystemInfo])]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Folder,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Name
    )
    $Directory = New-Object -TypeName System.IO.DirectoryInfo -ArgumentList $Folder
    # Iterate over the folder's entries (hidden and system included)
    ForEach ($Entry in $Directory.GetFileSystemInfos()) {
        # Determine if the name matches exactly
        If ([String]::Equals($Entry.Name, $Name, [System.StringComparison]::Ordinal) -eq $true) {
            # Name matches; return the entry
            Return $Entry
        }
    }
    # No entry matches; return null
    Return $null
}

# Test-OZOBuildFolderFile function
Function Test-OZOBuildFolderFile {
    <#
        .SYNOPSIS
        Runs phase 3 of build.json validation (disk) on the build-folder paths of a valid document.
        .DESCRIPTION
        The Test-OZOBuildFolderFile function walks each build-folder path one segment at a time from the build folder, and the first failing check decides its code: BJ-FILE-NOT-FOUND (no entry with exactly that name, or a folder on the way is a file), BJ-FILE-LINK (the entry is a symbolic link, junction or other reparse point), BJ-FILE-NOT-REGULAR (the path names a folder) or BJ-FILE-OUTSIDE (the full path isn't under the build folder; a second guard). Today the only build-folder path the Windows tool reads is source.file; the windows part's paths join when it is designed. It writes the errors to the pipeline, sorted.
        .PARAMETER LiteralPath
        Specifies the build folder.
        .PARAMETER Document
        Specifies the root node of a document that passed phase 2.
        .EXAMPLE
        Test-OZOBuildFolderFile -LiteralPath "C:\Builds\Example" -Document $Parsed.Document
        Writes the disk errors of the document's build-folder paths, or nothing when every file is in place.
        .INPUTS
        None. You can't pipe objects to Test-OZOBuildFolderFile.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$LiteralPath,
        [Parameter(Mandatory = $true)][PSCustomObject]$Document
    )
    Set-StrictMode -Version Latest
    # Create the error list and resolve the build folder's full path, without a trailing slash
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Root = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LiteralPath)).TrimEnd([Char]92, [Char]47)
    # Collect the build-folder paths: pointer and value
    $Paths = New-Object -TypeName "System.Collections.Generic.List[Object]"
    $Source = Get-OZOJsonMember -Node $Document -Key "source"
    # Determine if source is present as an object
    If ($null -ne $Source -and $Source.Kind -ceq "object") {
        # Value of source is an object; get its file member
        $File = Get-OZOJsonMember -Node $Source -Key "file"
        # Determine if source.file is present as a string
        If ($null -ne $File -and $File.Kind -ceq "string") {
            # Value of source.file is a string; add it to the paths
            $Paths.Add([PSCustomObject]@{ Pointer = "/source/file"; Value = [String]$File.Value })
        }
    }
    # Iterate over the paths
    ForEach ($BuildPath in $Paths) {
        # Split the path into segments and start at the build folder with no error
        $Segments = $BuildPath.Value.Split([Char]47)
        $Current = $Root
        $Code = $null
        # Iterate over the segments, from the build folder down
        For ($Index = 0; $Index -lt $Segments.Length; $Index++) {
            # Get the entry named exactly as the segment, and note whether it is the last
            $Entry = Get-OZOBuildFolderEntry -Folder $Current -Name $Segments[$Index]
            $IsLast = ($Index -eq ($Segments.Length - 1))
            # Determine if no entry has exactly that name
            If ($null -eq $Entry) {
                # Entry doesn't exist; set BJ-FILE-NOT-FOUND and stop walking
                $Code = "BJ-FILE-NOT-FOUND"
                Break
            }
            # Determine if the entry is a link or other reparse point
            If (($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                # Entry is a reparse point; set BJ-FILE-LINK and stop walking
                $Code = "BJ-FILE-LINK"
                Break
            }
            $IsFolder = (($Entry.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0)
            # Determine if a folder on the way is a file
            If ($IsLast -eq $false -and $IsFolder -eq $false) {
                # Folder on the way is a file; set BJ-FILE-NOT-FOUND and stop walking
                $Code = "BJ-FILE-NOT-FOUND"
                Break
            }
            # Determine if the path names a folder
            If ($IsLast -eq $true -and $IsFolder -eq $true) {
                # Path names a folder; set BJ-FILE-NOT-REGULAR and stop walking
                $Code = "BJ-FILE-NOT-REGULAR"
                Break
            }
            # Step down into the entry
            $Current = Join-Path -Path $Current -ChildPath $Entry.Name
        }
        # Determine if the walk passed but the full path is not under the build folder (the second guard)
        If ($null -eq $Code -and [System.IO.Path]::GetFullPath($Current).StartsWith($Root + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::Ordinal) -eq $false) {
            # Full path is outside the build folder; set BJ-FILE-OUTSIDE
            $Code = "BJ-FILE-OUTSIDE"
        }
        # Determine if the path failed a check
        If ($null -ne $Code) {
            # Path failed; report its code
            Add-OZOBuildJsonError -List $Errors -Code $Code -Pointer $BuildPath.Pointer -Message ("The file " + $BuildPath.Value + " in the build folder is missing (names are case-sensitive), not a regular file, a link or outside the folder.")
        }
    }
    # Write the errors, sorted
    Get-OZOSortedBuildJsonError -List $Errors
}

# Test-OZOBuildFolder function
Function Test-OZOBuildFolder {
    <#
        .SYNOPSIS
        Validates a build folder (phases 0 to 3) for the Windows tool.
        .DESCRIPTION
        The Test-OZOBuildFolder function runs phase 0 first: the folder must have an entry named exactly build.json (BJ-NO-BUILD-FILE), which is not a link (BJ-FILE-LINK at "") and is a regular file (BJ-FILE-NOT-REGULAR at ""). It then reads at most 65537 bytes and runs phases 1 and 2, then phase 3 (disk); each phase runs only if the earlier ones found nothing. It writes the errors to the pipeline, sorted, and nothing when the folder is valid. The tool runs it on the operator's folder and again on the staged copy. It throws System.IO.DirectoryNotFoundException when the folder itself doesn't exist (an engine-level failure, not a build.json error).
        .PARAMETER LiteralPath
        Specifies the build folder.
        .EXAMPLE
        @(Test-OZOBuildFolder -LiteralPath "C:\Builds\Example").Count -eq 0
        Returns $true when the build folder is valid.
        .INPUTS
        None. You can't pipe objects to Test-OZOBuildFolder.
        .OUTPUTS
        OZO.BuildJsonError
    #>
    [CmdletBinding()]
    [OutputType("OZO.BuildJsonError")]
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$LiteralPath
    )
    Set-StrictMode -Version Latest
    # Resolve the build folder's full path
    $Root = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LiteralPath))
    # Determine if the build folder doesn't exist
    If ([System.IO.Directory]::Exists($Root) -eq $false) {
        # Build folder doesn't exist; throw, as this is an engine failure, not a build.json error
        Throw (New-Object -TypeName System.IO.DirectoryNotFoundException -ArgumentList ("The build folder " + $Root + " doesn't exist."))
    }
    # Create the error list
    $Errors = New-Object -TypeName "System.Collections.Generic.List[Object]"
    # Find build.json by listing the folder (phase 0)
    $Entry = Get-OZOBuildFolderEntry -Folder $Root -Name "build.json"
    # Determine if no entry is named exactly build.json
    If ($null -eq $Entry) {
        # No build.json exists; report BJ-NO-BUILD-FILE
        Add-OZOBuildJsonError -List $Errors -Code "BJ-NO-BUILD-FILE" -Pointer "" -Message "The build folder has no file named exactly build.json."
    }
    # ElseIf determine if build.json is a link or other reparse point
    ElseIf (($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        # Entry build.json is a reparse point; report BJ-FILE-LINK
        Add-OZOBuildJsonError -List $Errors -Code "BJ-FILE-LINK" -Pointer "" -Message "build.json is a link or other reparse point."
    }
    # ElseIf determine if build.json is a folder
    ElseIf (($Entry.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        # Entry build.json is a folder; report BJ-FILE-NOT-REGULAR
        Add-OZOBuildJsonError -List $Errors -Code "BJ-FILE-NOT-REGULAR" -Pointer "" -Message "build.json is a folder, not a file."
    }
    # Determine if phase 0 found errors
    If ($Errors.Count -gt 0) {
        # Phase 0 found errors; write them and stop
        Get-OZOSortedBuildJsonError -List $Errors
        Return
    }
    # Open build.json to read at most 65537 bytes, enough to tell a too-large file
    $Stream = New-Object -TypeName System.IO.FileStream -ArgumentList $Entry.FullName, ([System.IO.FileMode]::Open), ([System.IO.FileAccess]::Read), ([System.IO.FileShare]::Read)
    # Try to read the bytes, closing the file whatever happens
    Try {
        $Buffer = New-Object -TypeName Byte[] -ArgumentList 65537
        $Total = 0
        # Iterate over reads until the buffer is full or the file ends
        While ($Total -lt $Buffer.Length) {
            $Read = $Stream.Read($Buffer, $Total, $Buffer.Length - $Total)
            # Determine if the end of the file was reached
            If ($Read -le 0) {
                # File ended; stop reading
                Break
            }
            $Total += $Read
        }
        # Success
    }
    Finally {
        # Close the file
        $Stream.Dispose()
    }
    # Copy the bytes read into an array of exactly that length
    $Bytes = New-Object -TypeName Byte[] -ArgumentList $Total
    [System.Array]::Copy($Buffer, $Bytes, $Total)
    # Run phase 1
    $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes $Bytes
    # Determine if phase 1 found errors
    If ($Parsed.Errors.Count -gt 0) {
        # Phase 1 found errors; iterate over them, writing each, and stop
        ForEach ($BuildJsonError in $Parsed.Errors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    # Run phase 2
    $StructureErrors = @(Test-OZOBuildJsonDocument -Document $Parsed.Document)
    # Determine if phase 2 found errors
    If ($StructureErrors.Count -gt 0) {
        # Phase 2 found errors; iterate over them, writing each, and stop
        ForEach ($BuildJsonError in $StructureErrors) {
            Write-Output -InputObject $BuildJsonError
        }
        Return
    }
    # Run phase 3, which writes its own errors
    Test-OZOBuildFolderFile -LiteralPath $Root -Document $Parsed.Document
}
