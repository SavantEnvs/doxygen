/** @file fixed.cpp Fixed input for the doxyfuzz tag-file, layout and msc targets. */

/** A documented class.
 *  \mscfile input.msc "message sequence"
 */
class Fixed
{
  public:
    /** Does a thing. @param x the value @return x+1 */
    int doit(int x);
};

/** A free function referencing Fixed::doit(). */
int helper(Fixed &f) { return f.doit(1); }
